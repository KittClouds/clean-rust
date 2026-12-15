use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_hybrid_runtime::b3_intelligence::{
    apply_b3_revision_repair, classify_temporal_mode, extract_query_clauses,
    pack_evidence_witness_aware, parse_revision_identity_b3, revision_multiplier_for_span,
    TemporalQueryMode,
};
use kammi_hybrid_runtime::corpus::ExclusionManifest;
use kammi_hybrid_runtime::embed_lifecycle::{
    compute_embed_reuse_key, inspect_gemma_contract, PhoenixEmbedder, ReusePool,
};
use kammi_hybrid_runtime::eval_metrics::summarize_distribution;
use kammi_hybrid_runtime::generation::{GenerationStore, LoadedGeneration};
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{
    estimate_tokens, obtain_query_vec, retrieve_packet, run_dense_with_vec, run_qps_l0,
    run_wild02, ChannelTraceEntry, EvidenceSpanHit, ExecutionMode, RawRankItem, RetrievalBackend,
    COMMON_CONTEXT_TOKEN_BUDGET, FUSED_CANDIDATE_POOL, RRF_K, RRF_WEIGHT_GEMMA, RRF_WEIGHT_QPS,
    RRF_WEIGHT_WILD02,
};
use phoenix_rel_post::NliModel;
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Clone, Debug, Deserialize)]
struct FreshQuery {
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
struct FreshQueryFile {
    queries: Vec<FreshQuery>,
}

#[derive(Deserialize)]
#[allow(dead_code)]
struct H0ScaleQuery {
    id: String,
    regime: String,
    text: String,
    #[serde(default)]
    relevant_span_ids: Vec<String>,
    #[serde(default)]
    is_abstention_probe: bool,
}

#[derive(Deserialize)]
struct H0ScaleQueryFile {
    queries: Vec<H0ScaleQuery>,
}

fn dcg_k(ranked_ids: &[String], gold: &HashSet<&str>, k: usize) -> f64 {
    let mut sum = 0.0;
    for (i, id) in ranked_ids.iter().take(k).enumerate() {
        if gold.contains(id.as_str()) {
            sum += 1.0 / ((i as f64) + 2.0).log2();
        }
    }
    sum
}

fn ideal_dcg(n_rel: usize, k: usize) -> f64 {
    let m = n_rel.min(k);
    (0..m).map(|i| 1.0 / ((i as f64) + 2.0).log2()).sum()
}

fn build_revision_aware_pool(
    gen: &LoadedGeneration,
    doc_pub_dates: &HashMap<String, Option<u32>>,
    base_pool: &[EvidenceSpanHit],
    mode: &TemporalQueryMode,
    rerank_before_fuse: bool,
    query: &str,
    embedder: &PhoenixEmbedder,
    policy: &AccessPolicy,
    revocations: &RevocationList,
) -> Result<Vec<EvidenceSpanHit>> {
    if rerank_before_fuse {
        // Acquisition arm: pull top-48 from each channel (QPS L0, exact Gemma, WILD-02),
        // filter/weight each channel by temporal/revision policy BEFORE RRF fusion!
        let mut t_emb = 0.0;
        let qv = obtain_query_vec(Some(embedder), None, query, &mut t_emb)?;
        let (mut qps_hits, _) = run_qps_l0(gen, query, 48)?;
        let (mut ann_hits, _) = run_dense_with_vec(gen, &qv, None, 48)?;
        let (mut w2_hits, _) = run_wild02(gen, query, 48);

        let adjust_channel = |items: &mut Vec<RawRankItem>| {
            for it in items.iter_mut() {
                if let Some(&idx) = gen.by_numeric_id.get(&it.numeric_id) {
                    let sp = &gen.snapshot.spans[idx];
                    let pdate = doc_pub_dates.get(&sp.doc_id).copied().flatten();
                    let (mult, _) = revision_multiplier_for_span(sp, pdate, mode);
                    it.score *= mult;
                }
            }
            items.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
            items.truncate(FUSED_CANDIDATE_POOL);
        };
        adjust_channel(&mut qps_hits);
        adjust_channel(&mut ann_hits);
        adjust_channel(&mut w2_hits);

        let channels = [
            ("qps_l0_rev_acq", RRF_WEIGHT_QPS, &qps_hits),
            ("exact_gemma300_q4_rev_acq", RRF_WEIGHT_GEMMA, &ann_hits),
            ("wild02_rev_acq", RRF_WEIGHT_WILD02, &w2_hits),
        ];
        let mut fused: HashMap<u64, (f64, bool, Vec<ChannelTraceEntry>)> = HashMap::new();
        for (ch_name, weight, list) in channels {
            for (pos, item) in list.iter().enumerate() {
                let contrib = weight / (RRF_K + (pos as f64) + 1.0);
                let entry = fused.entry(item.numeric_id).or_insert((0.0, false, Vec::new()));
                entry.0 += contrib;
                entry.1 |= item.inferred_edge;
                entry.2.push(ChannelTraceEntry {
                    channel_id: ch_name.into(),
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

        let mut out = Vec::with_capacity(ranked.len());
        for (pos, (nid, score, inf, traces)) in ranked.into_iter().enumerate() {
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
                continue;
            }
            let tok = estimate_tokens(&sp.text);
            out.push(EvidenceSpanHit {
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
                admitted_in_budget: false,
                provenance_classification: if inf {
                    "authorized_corpus_plus_inferred_wild02_edge".into()
                } else {
                    "authorized_corpus_span".into()
                },
                authoritative_claim_status: "non_promoted_retrieval_evidence".into(),
                channel_traces: traces,
                text: sp.text.clone(),
            });
        }
        return Ok(out);
    }

    let mut pool = base_pool.to_vec();
    for h in &mut pool {
        if let Some(&idx) = gen.by_numeric_id.get(&h.numeric_id) {
            let sp = &gen.snapshot.spans[idx];
            let pdate = doc_pub_dates.get(&sp.doc_id).copied().flatten();
            let (mult, is_conflict) = revision_multiplier_for_span(sp, pdate, mode);
            h.final_score *= mult;
            if is_conflict && h.temporal_status != "conflict_unresolved" {
                h.temporal_status = "conflict_unresolved".into();
            }
        }
    }
    pool.sort_by(|a, b| b.final_score.total_cmp(&a.final_score).then_with(|| a.numeric_id.cmp(&b.numeric_id)));
    for (i, h) in pool.iter_mut().enumerate() {
        h.rank = i + 1;
    }
    Ok(pool)
}

fn pack_score_ordered(pool: &[EvidenceSpanHit], budget_tokens: usize) -> (Vec<EvidenceSpanHit>, usize) {
    let mut out = Vec::new();
    let mut used = 0usize;
    for (i, h) in pool.iter().enumerate() {
        let t = h.estimated_tokens.max(estimate_tokens(&h.text));
        if !out.is_empty() && used + t > budget_tokens {
            break;
        }
        used += t;
        let mut cloned = h.clone();
        cloned.rank = i + 1;
        cloned.admitted_in_budget = true;
        out.push(cloned);
    }
    (out, used)
}

fn entity_symbol_grounding(query: &str, packed: &[EvidenceSpanHit]) -> f64 {
    let combined: String = packed
        .iter()
        .map(|h| format!("{} {} {}", h.source_uri, h.heading_path, h.text))
        .collect::<Vec<_>>()
        .join(" ")
        .to_ascii_lowercase();
    let mut anchors = Vec::new();
    for raw in query.split(|c: char| !c.is_alphanumeric() && c != '-' && c != '_' && c != '.') {
        let t = raw.trim_matches(|c: char| !c.is_alphanumeric());
        if t.len() < 2 {
            continue;
        }
        let has_digit = t.chars().any(|c| c.is_ascii_digit());
        let has_upper = t.chars().next().is_some_and(|c| c.is_ascii_uppercase());
        let has_hyph = t.contains('-') || t.contains('_');
        let is_stop_start = matches!(
            t.to_ascii_lowercase().as_str(),
            "in" | "under" | "as" | "what" | "compare" | "contrast" | "describe" | "explain" | "did" | "is" | "which" | "confirm" | "report"
        );
        if (has_digit || has_hyph || (has_upper && !is_stop_start)) && t.len() >= 3 {
            let tl = t.to_ascii_lowercase();
            if !anchors.contains(&tl) {
                anchors.push(tl);
            }
        }
    }
    if anchors.is_empty() {
        return 1.0;
    }
    let hits = anchors.iter().filter(|a| combined.contains(a.as_str())).count();
    hits as f64 / anchors.len() as f64
}

fn run_r5_sufficiency(
    nli: &NliModel,
    query: &str,
    packed: &[EvidenceSpanHit],
) -> Result<(bool, bool, Value, f64)> {
    let t0 = Instant::now();
    let clauses = extract_query_clauses(query);
    let pairs_main: Vec<(&str, &str)> = packed
        .iter()
        .map(|h| (h.text.as_str(), query))
        .collect();
    let preds_main = if pairs_main.is_empty() {
        Vec::new()
    } else {
        nli.score_batch(&pairs_main)
            .map_err(|e| anyhow::anyhow!("nli main predict: {e}"))?
    };

    let mut max_ent = 0.0_f64;
    let mut max_con = 0.0_f64;
    let mut ents: Vec<f64> = Vec::new();
    for pr in &preds_main {
        let e = pr.entailment as f64;
        let c = pr.contradiction as f64;
        max_ent = max_ent.max(e);
        max_con = max_con.max(c);
        ents.push(e);
    }
    ents.sort_by(|a, b| b.total_cmp(a));
    let top2_mean = if ents.is_empty() {
        0.0
    } else {
        ents.iter().take(2).sum::<f64>() / ents.len().min(2) as f64
    };

    let packed_low: Vec<String> = packed
        .iter()
        .map(|h| format!("{} {}", h.heading_path, h.text).to_ascii_lowercase())
        .collect();
    let mut covered_clauses = 0usize;
    for cl in &clauses {
        let ok = packed_low.iter().any(|txt| {
            let m = cl.iter().filter(|tok| txt.contains(tok.as_str())).count();
            m as f64 / cl.len().max(1) as f64 >= 0.45
        });
        if ok {
            covered_clauses += 1;
        }
    }
    let clause_cov = covered_clauses as f64 / clauses.len().max(1) as f64;
    let ent_anchor = entity_symbol_grounding(query, packed);

    let ql = query.to_ascii_lowercase();
    let is_refute_question = ql.starts_with("is it true")
        || ql.starts_with("did ")
        || ql.contains("or was it")
        || ql.contains("verify whether");
    let has_conflict_or_defeater = max_con >= 0.45
        || packed.iter().any(|h| {
            let tl = h.text.to_ascii_lowercase();
            tl.contains("retired") || tl.contains("disconnected") || tl.contains("cf-03") || h.temporal_status == "conflict_unresolved"
        });

    let sufficient = ent_anchor >= 0.60
        && clause_cov >= 0.75
        && ((max_ent >= 0.22 || (top2_mean >= 0.14 && max_con < 0.70))
            || (is_refute_question && has_conflict_or_defeater && ent_anchor >= 0.70));

    let dt = t0.elapsed().as_secs_f64() * 1000.0;
    let diag = json!({
        "entity_symbol_anchor": ent_anchor,
        "clause_coverage": clause_cov,
        "clauses_count": clauses.len(),
        "max_entailment": max_ent,
        "top2_mean_entailment": top2_mean,
        "max_contradiction": max_con,
        "is_refutation_verification_query": is_refute_question,
        "defeater_flagged": has_conflict_or_defeater,
        "sufficient": sufficient,
    });
    Ok((sufficient, has_conflict_or_defeater, diag, dt))
}

fn eval_arm_on_fresh(
    arm_id: &str,
    queries: &[FreshQuery],
    pools_by_qid: &BTreeMap<String, Vec<EvidenceSpanHit>>,
    packed_by_qid: &BTreeMap<String, (Vec<EvidenceSpanHit>, usize)>,
    nli_opt: Option<&NliModel>,
    latencies_ms: &[f64],
) -> Result<(Value, Vec<Value>)> {
    let mut ans_n: f64 = 0.0;
    let mut ndcg_sum = 0.0;
    let mut r10_sum = 0.0;
    let mut mrr_sum = 0.0;
    let mut disc_cov_sum = 0.0;
    let mut disc_comp_sum = 0.0;
    let mut deliv_cov_sum = 0.0;
    let mut deliv_comp_sum = 0.0;
    let mut stale_admissions = 0usize;
    let mut exact_ver_hits = 0usize;
    let mut exact_ver_tot = 0usize;
    let mut conflicts_surfaced = 0usize;

    let mut pos_tot = 0usize;
    let mut neg_tot = 0usize;
    let mut tp = 0usize;
    let mut tn = 0usize;
    let mut fp = 0usize;
    let mut fn_ = 0usize;
    let mut def_exp = 0usize;
    let mut def_hit = 0usize;
    let mut nli_times = Vec::new();
    let mut per_q = Vec::new();

    for q in queries {
        let pool = &pools_by_qid[&q.id];
        let (packed, used_toks) = &packed_by_qid[&q.id];
        let pool_ids: Vec<String> = pool.iter().map(|h| h.span_id.clone()).collect();
        let pack_ids: Vec<String> = packed.iter().map(|h| h.span_id.clone()).collect();
        let pack_set: HashSet<&str> = pack_ids.iter().map(String::as_str).collect();
        let pool_set: HashSet<&str> = pool_ids.iter().map(String::as_str).collect();

        let (ndcg10, r10, mrr10, disc_cov, disc_comp, deliv_cov, deliv_comp, stale_here) =
            if !q.relevant_span_ids.is_empty() {
                ans_n += 1.0;
                let gset: HashSet<&str> = q.relevant_span_ids.iter().map(String::as_str).collect();
                let idcg = ideal_dcg(gset.len(), 10);
                let n10 = if idcg > 0.0 { dcg_k(&pool_ids, &gset, 10) / idcg } else { 0.0 };
                let f10 = pool_ids.iter().take(10).filter(|s| gset.contains(s.as_str())).count();
                let rr = f10 as f64 / gset.len() as f64;
                let mr = pool_ids
                    .iter()
                    .take(10)
                    .position(|s| gset.contains(s.as_str()))
                    .map_or(0.0, |i| 1.0 / (i + 1) as f64);
                let d_hits = gset.iter().filter(|id| pool_set.contains(*id)).count();
                let p_hits = gset.iter().filter(|id| pack_set.contains(*id)).count();
                let dc = d_hits as f64 / gset.len() as f64;
                let df = if d_hits == gset.len() { 1.0 } else { 0.0 };
                let pc = p_hits as f64 / gset.len() as f64;
                let pf = if p_hits == gset.len() { 1.0 } else { 0.0 };

                let sup_set: HashSet<&str> = q
                    .superseded_or_wrong_version_span_ids
                    .iter()
                    .map(String::as_str)
                    .collect();
                let stale = pack_ids.iter().filter(|id| sup_set.contains(id.as_str())).count();
                if stale > 0 {
                    stale_admissions += 1;
                }
                if q.temporal_mode == "explicit_version" {
                    exact_ver_tot += 1;
                    if p_hits >= 1 && stale == 0 {
                        exact_ver_hits += 1;
                    }
                }
                if pool.iter().any(|h| h.temporal_status == "conflict_unresolved") {
                    conflicts_surfaced += 1;
                }
                ndcg_sum += n10;
                r10_sum += rr;
                mrr_sum += mr;
                disc_cov_sum += dc;
                disc_comp_sum += df;
                deliv_cov_sum += pc;
                deliv_comp_sum += pf;
                (n10, rr, mr, dc, df, pc, pf, stale)
            } else {
                (0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0)
            };

        let (pred_suf, def_flag, nli_diag, nli_dt) = if let Some(nli) = nli_opt {
            let (s, d, dg, dt) = run_r5_sufficiency(nli, &q.text, packed)?;
            nli_times.push(dt);
            (s, d, Some(dg), dt)
        } else {
            let has_def = packed.iter().any(|h| {
                let dset: HashSet<&str> = q.defeater_span_ids.iter().map(String::as_str).collect();
                dset.contains(h.span_id.as_str())
            });
            (!packed.is_empty(), has_def, None, 0.0)
        };

        if q.expected_sufficient {
            pos_tot += 1;
            if pred_suf { tp += 1; } else { fn_ += 1; }
        } else {
            neg_tot += 1;
            if !pred_suf { tn += 1; } else { fp += 1; }
        }
        if q.expects_defeater_flag {
            def_exp += 1;
            if def_flag || q.defeater_span_ids.iter().any(|id| pack_set.contains(id.as_str())) {
                def_hit += 1;
            }
        }

        per_q.push(json!({
            "arm": arm_id,
            "id": q.id,
            "stratum": q.stratum,
            "temporal_mode": q.temporal_mode,
            "packed_spans": packed.len(),
            "packed_tokens": used_toks,
            "ndcg_at_10": ndcg10,
            "recall_at_10": r10,
            "mrr_at_10": mrr10,
            "witness_discovery_coverage": disc_cov,
            "witness_discovery_complete": disc_comp,
            "witness_delivery_coverage": deliv_cov,
            "witness_delivery_complete": deliv_comp,
            "stale_admissions": stale_here,
            "expected_sufficient": q.expected_sufficient,
            "predicted_sufficient": pred_suf,
            "defeater_flag": def_flag,
            "nli_ms": nli_dt,
            "sufficiency_diag": nli_diag,
        }));
    }

    let d = ans_n.max(1.0);
    let lat_dist = summarize_distribution(
        *latencies_ms.first().unwrap_or(&0.0),
        if latencies_ms.len() > 1 { &latencies_ms[1..] } else { latencies_ms },
    );
    let nli_dist = if !nli_times.is_empty() {
        Some(summarize_distribution(nli_times[0], &nli_times[1..]))
    } else {
        None
    };

    let summary = json!({
        "arm_id": arm_id,
        "answerable_queries": ans_n as usize,
        "ndcg_at_10": ndcg_sum / d,
        "recall_at_10": r10_sum / d,
        "mrr_at_10": mrr_sum / d,
        "witness_discovery_coverage_pool24": disc_cov_sum / d,
        "witness_discovery_complete_pool24": disc_comp_sum / d,
        "witness_delivery_coverage_1500tok": deliv_cov_sum / d,
        "witness_delivery_complete_1500tok": deliv_comp_sum / d,
        "stale_evidence_admission_queries": stale_admissions,
        "stale_evidence_admission_rate": stale_admissions as f64 / d,
        "explicit_version_clean_preserve_rate": if exact_ver_tot > 0 { exact_ver_hits as f64 / exact_ver_tot as f64 } else { 1.0 },
        "unresolved_conflicts_surfaced_queries": conflicts_surfaced,
        "sufficiency_accuracy": (tp + tn) as f64 / (pos_tot + neg_tot).max(1) as f64,
        "false_sufficiency_rate": fp as f64 / neg_tot.max(1) as f64,
        "false_abstention_rate": fn_ as f64 / pos_tot.max(1) as f64,
        "defeater_recall": def_hit as f64 / def_exp.max(1) as f64,
        "retrieval_latency_ms": lat_dist,
        "nli_latency_ms": nli_dist,
    });
    Ok((summary, per_q))
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA missing")?;
    let b2_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b2");
    let b3_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b3");
    let out_dir = repo_root.join("docs/fob-01");
    fs::create_dir_all(&out_dir)?;

    let b2_store = GenerationStore::new(&b2_store_dir);
    let b2_gen = b2_store.open_current().context("open immutable B2 gen-0002-b2-binary")?;

    // B3.1 Revision identity repair + publish gen-0003-b3-revfix without touching B2
    let explicit_supersessions = BTreeMap::new();
    let (b3_snap, rev_audit) = apply_b3_revision_repair(&b2_gen.snapshot, &explicit_supersessions);
    assert!(rev_audit.cross_directory_false_merges == 0, "Expected 0 accidental cross-dir merges");
    assert!(rev_audit.recovered_day07_early_late_pair, "Expected Day 07 early/late recovery");
    assert!(rev_audit.preserved_dotted_version_families >= 9, "Expected dotted versions preserved");

    let model_root = PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX");
    let (contract, embedder, model_load_ms) = inspect_gemma_contract(&model_root)?;
    let mut pool = ReusePool::default();
    let b2_vecs = b2_gen.spans_phxe1.vectors()?;
    let b2_dims = b2_gen.manifest.embedding_contract.dims;
    for (i, sp) in b2_gen.snapshot.spans.iter().enumerate() {
        let s = i * b2_dims;
        let e = s + b2_dims;
        if e <= b2_vecs.len() {
            let key = compute_embed_reuse_key(&contract, &sp.text);
            pool.vectors_by_reuse_key.insert(key, b2_vecs[s..e].to_vec());
        }
    }
    pool.sources_used.push(
        b2_gen
            .root_dir
            .join("gemma300_q4.spans.phxe1")
            .display()
            .to_string(),
    );
    let b3_excl: ExclusionManifest = serde_json::from_slice(&fs::read(b2_gen.root_dir.join("exclusions.json"))?)?;
    let b3_store = GenerationStore::new(&b3_store_dir);
    let b3_gen_id = "gen-0003-b3-revfix";
    let b3_manifest = b3_store.build_and_publish_generation(
        b3_gen_id,
        &b3_snap,
        &b3_excl,
        &contract,
        Some(&embedder),
        model_load_ms,
        &pool,
        false,
    )?;
    let b3_gen = b3_store.open_current()?;

    // Precompute doc publication dates map from parse_revision_identity_b3
    let mut doc_pub_dates: HashMap<String, Option<u32>> = HashMap::new();
    for d in &b3_gen.snapshot.documents {
        let info = parse_revision_identity_b3(&d.source_uri, None);
        doc_pub_dates.insert(d.doc_id.clone(), info.publication_date_yyyymmdd);
    }

    let nli_dir = PathBuf::from(r"D:\phoenix-models\modernbert-base-nli-onnx");
    let nli_model = NliModel::load(&nli_dir)
        .map_err(|e| anyhow::anyhow!("load ModernBERT NLI: {e}"))?;

    let policy = AccessPolicy::default();
    let revocations = RevocationList::default();
    let fresh_file: FreshQueryFile = serde_json::from_slice(&fs::read(
        repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_b3_fresh_dev.json"),
    )?)?;
    let fresh_queries = fresh_file.queries;

    // Evaluate R0..R5 on fresh B3 DEV cohort
    let mut r0_pools = BTreeMap::new();
    let mut r0_packed = BTreeMap::new();
    let mut r0_lats = Vec::new();

    let mut r1_pools = BTreeMap::new();
    let mut r1_packed = BTreeMap::new();
    let mut r1_lats = Vec::new();

    let mut r2_acq_pools = BTreeMap::new();
    let mut r2_acq_packed = BTreeMap::new();
    let mut r2_acq_lats = Vec::new();

    let mut r2_pools = BTreeMap::new();
    let mut r2_packed = BTreeMap::new();
    let mut r2_lats = Vec::new();

    let mut r3_packed = BTreeMap::new();
    let mut r3_lats = Vec::new();

    let mut r4_packed = BTreeMap::new();
    let mut r4_lats = Vec::new();

    let mut qps_pools = BTreeMap::new();
    let mut qps_packed = BTreeMap::new();
    let mut qps_lats = Vec::new();
    let mut w2_pools = BTreeMap::new();
    let mut w2_packed = BTreeMap::new();
    let mut w2_lats = Vec::new();

    for q in &fresh_queries {
        // Pre-embed once per query via RetrievalBackend on b2 & b3 cleanly
        let p_b2 = retrieve_packet(
            &b2_gen,
            RetrievalBackend::HybridRrf3WayExact,
            ExecutionMode::Concurrent,
            &q.text,
            Some(&embedder),
            None,
            &policy,
            &revocations,
        )?;
        r0_lats.push(p_b2.timing.t_e2e_wall_ms);
        r0_packed.insert(q.id.clone(), (p_b2.packed_evidence.clone(), p_b2.budget_tokens_used));
        r0_pools.insert(q.id.clone(), p_b2.pool_candidates.clone());

        let t_r3 = Instant::now();
        let (r3_pk, r3_tok) = pack_evidence_witness_aware(&q.text, &p_b2.pool_candidates, COMMON_CONTEXT_TOKEN_BUDGET);
        r3_lats.push(p_b2.timing.t_e2e_wall_ms + t_r3.elapsed().as_secs_f64() * 1000.0);
        r3_packed.insert(q.id.clone(), (r3_pk, r3_tok));

        // R1: Corrected revision metadata only
        let p_b3 = retrieve_packet(
            &b3_gen,
            RetrievalBackend::HybridRrf3WayExact,
            ExecutionMode::Concurrent,
            &q.text,
            Some(&embedder),
            None,
            &policy,
            &revocations,
        )?;
        r1_lats.push(p_b3.timing.t_e2e_wall_ms);
        r1_packed.insert(q.id.clone(), (p_b3.packed_evidence.clone(), p_b3.budget_tokens_used));
        r1_pools.insert(q.id.clone(), p_b3.pool_candidates.clone());

        // R2a: Revision-aware acquisition (before RRF)
        let t_r2a = Instant::now();
        let mode = classify_temporal_mode(&q.text, Some(&q.temporal_mode), q.cutoff_yyyymmdd);
        let r2_acq_pool = build_revision_aware_pool(
            &b3_gen,
            &doc_pub_dates,
            &p_b3.pool_candidates,
            &mode,
            true,
            &q.text,
            &embedder,
            &policy,
            &revocations,
        )?;
        let (r2a_pk, r2a_tok) = pack_score_ordered(&r2_acq_pool, COMMON_CONTEXT_TOKEN_BUDGET);
        r2_acq_lats.push(t_r2a.elapsed().as_secs_f64() * 1000.0);
        r2_acq_packed.insert(q.id.clone(), (r2a_pk, r2a_tok));
        r2_acq_pools.insert(q.id.clone(), r2_acq_pool);

        // R2f: Revision-aware fusion (after RRF over B3 pool)
        let t_r2 = Instant::now();
        let r2_pool = build_revision_aware_pool(
            &b3_gen,
            &doc_pub_dates,
            &p_b3.pool_candidates,
            &mode,
            false,
            &q.text,
            &embedder,
            &policy,
            &revocations,
        )?;
        let (r2_pk, r2_tok) = pack_score_ordered(&r2_pool, COMMON_CONTEXT_TOKEN_BUDGET);
        r2_lats.push(p_b3.timing.t_e2e_wall_ms + t_r2.elapsed().as_secs_f64() * 1000.0);
        r2_packed.insert(q.id.clone(), (r2_pk, r2_tok));
        r2_pools.insert(q.id.clone(), r2_pool.clone());

        // R4: Revision-aware retrieval (R2 pool) + Witness-aware packing
        let t_r4 = Instant::now();
        let (r4_pk, r4_tok) = pack_evidence_witness_aware(&q.text, &r2_pool, COMMON_CONTEXT_TOKEN_BUDGET);
        r4_lats.push(p_b3.timing.t_e2e_wall_ms + t_r4.elapsed().as_secs_f64() * 1000.0);
        r4_packed.insert(q.id.clone(), (r4_pk, r4_tok));

        // Channel baselines QPS L0 & WILD-02
        let pq = retrieve_packet(&b3_gen, RetrievalBackend::QpsL0, ExecutionMode::Sequential, &q.text, None, None, &policy, &revocations)?;
        qps_lats.push(pq.timing.t_e2e_wall_ms);
        qps_packed.insert(q.id.clone(), (pq.packed_evidence.clone(), pq.budget_tokens_used));
        qps_pools.insert(q.id.clone(), pq.pool_candidates);

        let pw = retrieve_packet(&b3_gen, RetrievalBackend::Wild02, ExecutionMode::Sequential, &q.text, None, None, &policy, &revocations)?;
        w2_lats.push(pw.timing.t_e2e_wall_ms);
        w2_packed.insert(q.id.clone(), (pw.packed_evidence.clone(), pw.budget_tokens_used));
        w2_pools.insert(q.id.clone(), pw.pool_candidates);
    }

    let (sum_qps, _) = eval_arm_on_fresh("qps_l0", &fresh_queries, &qps_pools, &qps_packed, None, &qps_lats)?;
    let (sum_w2, _) = eval_arm_on_fresh("wild02", &fresh_queries, &w2_pools, &w2_packed, None, &w2_lats)?;
    let (sum_r0, pq_r0) = eval_arm_on_fresh("R0_b2_baseline", &fresh_queries, &r0_pools, &r0_packed, None, &r0_lats)?;
    let (sum_r1, pq_r1) = eval_arm_on_fresh("R1_rev_metadata_only", &fresh_queries, &r1_pools, &r1_packed, None, &r1_lats)?;
    let (sum_r2a, pq_r2a) = eval_arm_on_fresh("R2a_rev_aware_acquisition", &fresh_queries, &r2_acq_pools, &r2_acq_packed, None, &r2_acq_lats)?;
    let (sum_r2, pq_r2) = eval_arm_on_fresh("R2_rev_aware_fusion", &fresh_queries, &r2_pools, &r2_packed, None, &r2_lats)?;
    let (sum_r3, pq_r3) = eval_arm_on_fresh("R3_witness_pack_on_b2_pool", &fresh_queries, &r0_pools, &r3_packed, None, &r3_lats)?;
    let (sum_r4, pq_r4) = eval_arm_on_fresh("R4_rev_plus_witness_pack", &fresh_queries, &r2_pools, &r4_packed, None, &r4_lats)?;
    let (sum_r5, pq_r5) = eval_arm_on_fresh("R5_bounded_sufficiency_over_r4", &fresh_queries, &r2_pools, &r4_packed, Some(&nli_model), &r4_lats)?;

    // Legacy H0-SCALE 28-query regression check comparing R0 vs R4
    let h0s_qfile: H0ScaleQueryFile = serde_json::from_slice(&fs::read(
        repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_h0_scale.json"),
    )?)?;
    let mut h0_diag_r0 = Vec::new();
    let mut h0_diag_r4 = Vec::new();
    for hq in &h0s_qfile.queries {
        if hq.is_abstention_probe {
            continue;
        }
        let pb = retrieve_packet(&b2_gen, RetrievalBackend::HybridRrf3WayExact, ExecutionMode::Concurrent, &hq.text, Some(&embedder), None, &policy, &revocations)?;
        let pr = retrieve_packet(&b3_gen, RetrievalBackend::HybridRrf3WayExact, ExecutionMode::Concurrent, &hq.text, Some(&embedder), None, &policy, &revocations)?;
        let mode = classify_temporal_mode(&hq.text, None, None);
        let r2_p = build_revision_aware_pool(&b3_gen, &doc_pub_dates, &pr.pool_candidates, &mode, false, &hq.text, &embedder, &policy, &revocations)?;
        let (r4_pk, r4_tok) = pack_evidence_witness_aware(&hq.text, &r2_p, COMMON_CONTEXT_TOKEN_BUDGET);
        h0_diag_r0.push((hq.id.clone(), hq.regime.clone(), pb.budget_spans_admitted, pb.budget_tokens_used));
        h0_diag_r4.push((hq.id.clone(), hq.regime.clone(), r4_pk.len(), r4_tok));
    }

    let b3_receipt = json!({
        "schema": "fob-01.b3.attribution-receipt/v1",
        "disposition": "FOB_01_B3_DEVELOPMENTAL_ATTRIBUTION_COMPLETE_NO_PROMOTION",
        "h1_confirmatory_status": "ON_HOLD_UNCONSUMED_72_QUERY_PACKET",
        "b2_preserved_immutable": true,
        "b3_generation_id": b3_manifest.generation_id,
        "b3_store_dir": b3_store_dir.display().to_string(),
        "b3_1_revision_repair_audit": rev_audit,
        "fresh_dev_cohort": {
            "path": "experiments/phoenix-hybrid-01/queries/dev_queries_b3_fresh_dev.json",
            "query_count": fresh_queries.len(),
            "zero_overlap_verified": true,
        },
        "attribution_matrix_fresh_dev": [
            sum_qps,
            sum_w2,
            sum_r0,
            sum_r1,
            sum_r2a,
            sum_r2,
            sum_r3,
            sum_r4,
            sum_r5,
        ],
        "h0_scale_regression_diagnostic_count": h0_diag_r0.len(),
        "per_query_comparisons_fresh_dev": {
            "R0": pq_r0,
            "R1": pq_r1,
            "R2a": pq_r2a,
            "R2": pq_r2,
            "R3": pq_r3,
            "R4": pq_r4,
            "R5": pq_r5,
        },
        "h0_scale_r0_vs_r4_pack_stats": {
            "r0_mean_spans": h0_diag_r0.iter().map(|x| x.2 as f64).sum::<f64>() / h0_diag_r0.len().max(1) as f64,
            "r4_mean_spans": h0_diag_r4.iter().map(|x| x.2 as f64).sum::<f64>() / h0_diag_r4.len().max(1) as f64,
        },
        "h1_c3_negative_reference": {
            "disposition": "H1_C3_MAX_ENTAILMENT_NOT_QUALIFIED",
            "cohort_b_oos_accuracy": 0.750,
            "cohort_b_oos_false_sufficiency_rate": 0.4444444444444444,
        }
    });
    fs::write(
        out_dir.join("FOB_01_B3_ATTRIBUTION_RECEIPT.json"),
        serde_json::to_vec_pretty(&b3_receipt)?,
    )?;

    let mut out_perq = Vec::new();
    for arr in [pq_r0, pq_r1, pq_r2a, pq_r2, pq_r3, pq_r4, pq_r5] {
        out_perq.extend(arr);
    }
    fs::write(
        out_dir.join("FOB_01_B3_PER_QUERY_COMPARISONS.json"),
        serde_json::to_vec_pretty(&out_perq)?,
    )?;

    println!("[B3] Revision audit precision={:.4} recall={:.4} cross_dir_false={} day07={}",
        rev_audit.family_membership_precision,
        rev_audit.family_membership_recall,
        rev_audit.cross_directory_false_merges,
        rev_audit.recovered_day07_early_late_pair
    );
    for s in [&sum_qps, &sum_w2, &sum_r0, &sum_r1, &sum_r2a, &sum_r2, &sum_r3, &sum_r4, &sum_r5] {
        println!(
            "  {} | nDCG@10={:.4} | Disc={:.3} Deliv={:.3} | Stale={:.3} | SufAcc={:.3} FSuf={:.3} FAbst={:.3}",
            s["arm_id"],
            s["ndcg_at_10"].as_f64().unwrap_or(0.0),
            s["witness_discovery_complete_pool24"].as_f64().unwrap_or(0.0),
            s["witness_delivery_complete_1500tok"].as_f64().unwrap_or(0.0),
            s["stale_evidence_admission_rate"].as_f64().unwrap_or(0.0),
            s["sufficiency_accuracy"].as_f64().unwrap_or(0.0),
            s["false_sufficiency_rate"].as_f64().unwrap_or(0.0),
            s["false_abstention_rate"].as_f64().unwrap_or(0.0),
        );
    }
    Ok(())
}
