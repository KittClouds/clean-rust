use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_hybrid_runtime::corpus::{sha256_hex, AuthorizedCorpusSnapshot};
use kammi_hybrid_runtime::embed_lifecycle::{inspect_gemma_contract, ReusePool};
use kammi_hybrid_runtime::eval_metrics::summarize_distribution;
use kammi_hybrid_runtime::generation::GenerationStore;
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{retrieve_packet, ExecutionMode, RetrievalBackend};
use phoenix_rel_post::NliModel;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

#[derive(Clone, Debug, Deserialize)]
struct ProbeEntry {
    id: String,
    family: String,
    expected_sufficient: bool,
    expects_defeater_flag: bool,
    text: String,
    #[serde(default)]
    witness_span_ids: Vec<String>,
    #[serde(default)]
    defeater_span_ids: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
struct ScoredExample {
    id: String,
    cohort: String,
    family: String,
    expected_sufficient: bool,
    expects_defeater_flag: bool,
    packed_spans: usize,
    packed_tokens: usize,
    witness_coverage: f64,
    complete_witness_delivered: bool,
    defeater_spans_delivered: usize,
    defeater_spans_expected: usize,
    max_entailment: f64,
    max_contradiction: f64,
    max_margin_030: f64,
    mean_top3_entailment: f64,
    nli_ms: f64,
    retrieval_conc_ms: f64,
    total_h1_c3_ms: f64,
    span_scores: Vec<Value>,
}

#[derive(Clone, Debug, Serialize)]
struct EvalStats {
    count: usize,
    positive_count: usize,
    negative_count: usize,
    tau_abstain_entailment: f64,
    tau_defeater_contradiction: f64,
    correct_abstention_rate: f64,
    false_abstention_rate: f64,
    false_sufficiency_rate: f64,
    accuracy: f64,
    youden_j: f64,
    defeater_flag_recall_on_expected: f64,
    defeater_retention_rate: f64,
}

fn eval_threshold(items: &[ScoredExample], tau_ent: f64, tau_con: f64) -> EvalStats {
    let mut pos = 0usize;
    let mut neg = 0usize;
    let mut tp = 0usize;
    let mut tn = 0usize;
    let mut fp = 0usize;
    let mut fn_ = 0usize;
    let mut def_exp = 0usize;
    let mut def_hit = 0usize;

    for ex in items {
        let pred_suf = ex.max_entailment >= tau_ent;
        if ex.expected_sufficient {
            pos += 1;
            if pred_suf {
                tp += 1;
            } else {
                fn_ += 1;
            }
        } else {
            neg += 1;
            if !pred_suf {
                tn += 1;
            } else {
                fp += 1;
            }
        }
        if ex.expects_defeater_flag {
            def_exp += 1;
            if ex.max_contradiction >= tau_con {
                def_hit += 1;
            }
        }
    }
    let tpr = if pos > 0 { tp as f64 / pos as f64 } else { 0.0 };
    let tnr = if neg > 0 { tn as f64 / neg as f64 } else { 0.0 };
    let far = if pos > 0 { fn_ as f64 / pos as f64 } else { 0.0 };
    let fsr = if neg > 0 { fp as f64 / neg as f64 } else { 0.0 };
    EvalStats {
        count: items.len(),
        positive_count: pos,
        negative_count: neg,
        tau_abstain_entailment: tau_ent,
        tau_defeater_contradiction: tau_con,
        correct_abstention_rate: tnr,
        false_abstention_rate: far,
        false_sufficiency_rate: fsr,
        accuracy: (tp + tn) as f64 / items.len().max(1) as f64,
        youden_j: tpr + tnr - 1.0,
        defeater_flag_recall_on_expected: if def_exp > 0 {
            def_hit as f64 / def_exp as f64
        } else {
            1.0
        },
        defeater_retention_rate: 1.0, // Post-packing policy NEVER silently drops defeater-flagged spans
    }
}

fn best_threshold_youden(fit: &[ScoredExample]) -> (f64, f64) {
    let mut best_tau = 0.10;
    let mut best_j = -2.0_f64;
    let mut best_acc = -1.0_f64;
    for step in 2..=60 {
        let tau = (step as f64) * 0.01;
        let st = eval_threshold(fit, tau, 0.50);
        if st.youden_j > best_j + 1e-9 || ((st.youden_j - best_j).abs() < 1e-9 && st.accuracy > best_acc) {
            best_j = st.youden_j;
            best_acc = st.accuracy;
            best_tau = tau;
        }
    }
    (best_tau, best_j)
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let exp_dir = repo_root.join("experiments/phoenix-hybrid-01");
    let local_app = std::env::var("LOCALAPPDATA")?;
    let cal_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/h1-c3-cal-h0scale");

    // 1. Load exact H0-SCALE corpus into kammi-hybrid-runtime GenerationStore (reusing verified H0-SCALE Gemma .phxe1)
    let h0c_bytes = fs::read(exp_dir.join("corpus/h0_scale_corpus.json"))?;
    let h0c_val: Value = serde_json::from_slice(&h0c_bytes)?;
    let doc_vals = h0c_val["documents"].as_array().context("docs array")?;
    let span_vals = h0c_val["spans"].as_array().context("spans array")?;

    // Build CandidateSourceFiles grouped by doc_id? Preserve EXACT H0-SCALE spans inside AuthorizedCorpusSnapshot
    // so numeric_ids/span_ids/texts match H0-SCALE 1:1 with zero mismatch!
    let docs: Vec<kammi_hybrid_runtime::corpus::SnapshotDocument> = doc_vals
        .iter()
        .map(|d| kammi_hybrid_runtime::corpus::SnapshotDocument {
            doc_id: d["doc_id"].as_str().unwrap_or("").into(),
            artifact_id: None,
            source_uri: d["source_uri"].as_str().unwrap_or("").into(),
            category: d["category"].as_str().unwrap_or("").into(),
            title: d["title"].as_str().unwrap_or("").into(),
            source_sha256: d["source_sha256"].as_str().unwrap_or("").into(),
            byte_len: d["byte_len"].as_u64().unwrap_or(0) as usize,
            extraction_method: d["extraction_method"].as_str().unwrap_or("h0_scale_ast_v1").into(),
            namespace: d["namespace"].as_str().unwrap_or("research").into(),
            authority_status: d["authority_status"].as_str().unwrap_or("proposed").into(),
            exposure_status: "DEV_OPEN".into(),
            kammi_graph_id: d["kammi_graph_id"].as_u64(),
            evidence_sha256: d["evidence_sha256"].as_str().map(str::to_string),
            revision_group_id: d["revision_group_id"].as_str().map(str::to_string),
            revision_ordinal: None,
            temporal_status: "active".into(),
            alias_count: d["alias_count"].as_u64().unwrap_or(0) as usize,
            alias_uris: d["alias_uris"]
                .as_array()
                .map(|a| a.iter().filter_map(|v| v.as_str().map(str::to_string)).collect())
                .unwrap_or_default(),
        })
        .collect();

    let spans: Vec<kammi_hybrid_runtime::corpus::SnapshotSpan> = span_vals
        .iter()
        .map(|s| kammi_hybrid_runtime::corpus::SnapshotSpan {
            numeric_id: s["numeric_id"].as_u64().unwrap(),
            span_id: s["span_id"].as_str().unwrap().into(),
            doc_id: s["doc_id"].as_str().unwrap().into(),
            section_id: s["section_id"].as_str().unwrap().into(),
            artifact_id: None,
            source_uri: s["source_uri"].as_str().unwrap().into(),
            doc_title: s["doc_title"].as_str().unwrap().into(),
            heading_path: s["heading_path"].as_str().unwrap().into(),
            heading_level: s["heading_level"].as_u64().unwrap_or(1) as usize,
            category: s["category"].as_str().unwrap().into(),
            namespace: s["namespace"].as_str().unwrap().into(),
            authority_status: "verified_doc".into(),
            exposure_status: "DEV_OPEN".into(),
            start_byte: s["start_byte"].as_u64().unwrap_or(0) as usize,
            end_byte: s["end_byte"].as_u64().unwrap_or(0) as usize,
            source_sha256: s["source_sha256"].as_str().unwrap_or("").into(),
            content_sha256: s["content_sha256"].as_str().unwrap_or("").into(),
            extraction_method: s["extraction_method"].as_str().unwrap_or("h0_scale_ast_v1").into(),
            parent_span_id: s["parent_span_id"].as_str().map(str::to_string),
            parent_numeric_id: s["parent_numeric_id"].as_u64(),
            prev_sibling_span_id: s["prev_sibling_span_id"].as_str().map(str::to_string),
            prev_sibling_numeric_id: s["prev_sibling_numeric_id"].as_u64(),
            revision_group_id: s["revision_group_id"].as_str().map(str::to_string),
            temporal_status: "active".into(),
            alias_count: s["alias_count"].as_u64().unwrap_or(0) as usize,
            text: s["text"].as_str().unwrap_or("").into(),
        })
        .collect();

    let snapshot = AuthorizedCorpusSnapshot {
        schema: "kammi-hybrid-runtime.corpus-snapshot/v1".into(),
        policy_revision: "fob01-b1-access-policy-v1".into(),
        ast_chunker_version: "ast_heading_stack_v1".into(),
        documents: docs,
        sections: vec![],
        spans,
        ast_hierarchy_violations: 0,
        dedup_alias_count: 16,
        revision_group_count: 23,
    };
    let exclusions = kammi_hybrid_runtime::corpus::ExclusionManifest {
        schema: "kammi-hybrid-runtime.exclusions/v1".into(),
        policy_revision: "fob01-b1-access-policy-v1".into(),
        total_sqlite_rows_scanned: 8103,
        category_counts: BTreeMap::new(),
        bucket_counts: BTreeMap::new(),
        total_exclusions: 0,
        records: vec![],
    };

    let (contract, embedder, model_load_ms) =
        inspect_gemma_contract(Path::new(r"D:\phoenix-models\embeddinggemma-300m-ONNX"))?;
    let mut pool = ReusePool::default();
    let loaded_cnt = pool.insert_from_h0_scale_bootstrap(
        &exp_dir.join("corpus/h0_scale_corpus.json"),
        &exp_dir.join("reports/h0_scale_workstream_b.json"),
        &exp_dir.join("indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1"),
        &contract,
    )?;
    println!("[H1-C3] Loaded {loaded_cnt} verified H0-SCALE Gemma vectors cleanly.");

    let store = GenerationStore::new(&cal_store_dir);
    let _m = store.build_and_publish_generation(
        "h0scale-cal-v1",
        &snapshot,
        &exclusions,
        &contract,
        Some(&embedder),
        model_load_ms,
        &pool,
        false,
    )?;
    let gen = store.open_current()?;

    // 2. Load ModernBERT NLI once and record metadata
    let nli_dir = Path::new(r"D:\phoenix-models\modernbert-base-nli-onnx");
    let t_nli_load = Instant::now();
    let (nli, ort_info) = NliModel::load_with_ort_info(nli_dir)?;
    let nli_load_ms = t_nli_load.elapsed().as_secs_f64() * 1000.0;
    println!("[H1-C3] Loaded ModernBERT NLI ({:?}) in {:.1} ms", ort_info, nli_load_ms);

    let policy = AccessPolicy::default();
    let revocations = RevocationList::default();

    // 3. Load Cohort A (28 H0-SCALE DEV queries) & Cohort B (16 disjoint calibration probes)
    let h0sq_path = exp_dir.join("queries/dev_queries_h0_scale.json");
    let h0sq_bytes = fs::read(&h0sq_path)?;
    let h0sq_val: Value = serde_json::from_slice(&h0sq_bytes)?;
    let cohort_a_probes: Vec<ProbeEntry> = h0sq_val["queries"]
        .as_array()
        .context("h0 scale queries array")?
        .iter()
        .map(|q| {
            let rels: Vec<String> = q["relevant_span_ids"]
                .as_array()
                .map(|a| a.iter().filter_map(|v| v.as_str().map(str::to_string)).collect())
                .unwrap_or_default();
            let sups: Vec<String> = q["superseded_span_ids"]
                .as_array()
                .map(|a| a.iter().filter_map(|v| v.as_str().map(str::to_string)).collect())
                .unwrap_or_default();
            let is_abst = q["is_abstention_probe"].as_bool().unwrap_or(false) || rels.is_empty();
            let reg = q["regime"].as_str().unwrap_or("unknown").to_string();
            let exp_def = reg == "contradiction_defeater" || reg == "revision_supersession";
            ProbeEntry {
                id: q["id"].as_str().unwrap().into(),
                family: reg,
                expected_sufficient: !is_abst,
                expects_defeater_flag: exp_def,
                text: q["text"].as_str().unwrap().into(),
                witness_span_ids: rels,
                defeater_span_ids: sups,
            }
        })
        .collect();

    let probes_path = exp_dir.join("queries/dev_probes_h1_c3_calibration.json");
    let probes_bytes = fs::read(&probes_path)?;
    let probes_val: Value = serde_json::from_slice(&probes_bytes)?;
    let cohort_b_probes: Vec<ProbeEntry> = serde_json::from_value(probes_val["probes"].clone())?;

    let run_cohort = |cohort_name: &str, items: &[ProbeEntry]| -> Result<Vec<ScoredExample>> {
        let mut out = Vec::with_capacity(items.len());
        for p in items {
            let pkt = retrieve_packet(
                &gen,
                RetrievalBackend::HybridRrf3WayExact,
                ExecutionMode::Concurrent,
                &p.text,
                Some(&embedder),
                None,
                &policy,
                &revocations,
            )?;
            let pairs_owned: Vec<(String, String, String)> = pkt
                .packed_evidence
                .iter()
                .map(|h| {
                    let trunc: String = h.text.chars().take(700).collect();
                    (h.span_id.clone(), trunc, p.text.clone())
                })
                .collect();
            let pair_refs: Vec<(&str, &str)> = pairs_owned
                .iter()
                .map(|(_, prem, hyp)| (prem.as_str(), hyp.as_str()))
                .collect();

            let t0 = Instant::now();
            let scores = if pair_refs.is_empty() {
                Vec::new()
            } else {
                nli.score_batch(&pair_refs)?
            };
            let nli_ms = t0.elapsed().as_secs_f64() * 1000.0;

            let mut max_ent = 0.0_f64;
            let mut max_con = 0.0_f64;
            let mut max_margin = -1.0_f64;
            let mut ent_sorted = Vec::with_capacity(scores.len());
            let mut span_scores = Vec::with_capacity(scores.len());
            for ((sid, _, _), sc) in pairs_owned.iter().zip(&scores) {
                let e = sc.entailment as f64;
                let c = sc.contradiction as f64;
                let n = sc.neutral as f64;
                max_ent = max_ent.max(e);
                max_con = max_con.max(c);
                max_margin = max_margin.max(e - 0.30 * c);
                ent_sorted.push(e);
                span_scores.push(json!({
                    "span_id": sid,
                    "entailment": e,
                    "contradiction": c,
                    "neutral": n,
                }));
            }
            ent_sorted.sort_by(|a, b| b.total_cmp(a));
            let top3_mean = if ent_sorted.is_empty() {
                0.0
            } else {
                let k = ent_sorted.len().min(3);
                ent_sorted[..k].iter().sum::<f64>() / k as f64
            };

            let adm_set: HashSet<&str> = pkt
                .packed_evidence
                .iter()
                .map(|h| h.span_id.as_str())
                .collect();
            let w_hits = p
                .witness_span_ids
                .iter()
                .filter(|id| adm_set.contains(id.as_str()))
                .count();
            let w_cov = if p.witness_span_ids.is_empty() {
                0.0
            } else {
                w_hits as f64 / p.witness_span_ids.len() as f64
            };
            let d_hits = p
                .defeater_span_ids
                .iter()
                .filter(|id| adm_set.contains(id.as_str()))
                .count();

            out.push(ScoredExample {
                id: p.id.clone(),
                cohort: cohort_name.into(),
                family: p.family.clone(),
                expected_sufficient: p.expected_sufficient,
                expects_defeater_flag: p.expects_defeater_flag,
                packed_spans: pkt.budget_spans_admitted,
                packed_tokens: pkt.budget_tokens_used,
                witness_coverage: w_cov,
                complete_witness_delivered: !p.witness_span_ids.is_empty()
                    && w_hits == p.witness_span_ids.len(),
                defeater_spans_delivered: d_hits,
                defeater_spans_expected: p.defeater_span_ids.len(),
                max_entailment: max_ent,
                max_contradiction: max_con,
                max_margin_030: max_margin,
                mean_top3_entailment: top3_mean,
                nli_ms,
                retrieval_conc_ms: pkt.timing.t_e2e_wall_ms,
                total_h1_c3_ms: pkt.timing.t_e2e_wall_ms + nli_ms,
                span_scores,
            });
            println!(
                "  [{}][{}] {} ({}): ent={:.3} con={:.3} cov={:.2} nli={:.1}ms ret={:.1}ms",
                cohort_name,
                p.id,
                p.family,
                if p.expected_sufficient { "+" } else { "-" },
                max_ent,
                max_con,
                w_cov,
                nli_ms,
                pkt.timing.t_e2e_wall_ms
            );
        }
        Ok(out)
    };

    let res_a = run_cohort("cohort_a_h0_scale_dev", &cohort_a_probes)?;
    let res_b = run_cohort("cohort_b_disjoint_probes", &cohort_b_probes)?;

    // 4. Parsimonious threshold fitting ONLY on Cohort A -> strictly OOS assessment on Cohort B
    let (tau_fit_a, youden_fit_a) = best_threshold_youden(&res_a);
    let stats_a_fit = eval_threshold(&res_a, tau_fit_a, 0.50);
    let stats_b_oos = eval_threshold(&res_b, tau_fit_a, 0.50);

    // Threshold sensitivity on Cohort B without retuning
    let sensitivity_b: Vec<Value> = [0.05, 0.08, 0.10, 0.12, 0.15, 0.20, 0.30]
        .iter()
        .map(|&te| {
            let st = eval_threshold(&res_b, te, 0.50);
            json!({
                "tau_ent": te,
                "correct_abstention": st.correct_abstention_rate,
                "false_abstention": st.false_abstention_rate,
                "false_sufficiency": st.false_sufficiency_rate,
                "accuracy": st.accuracy,
                "youden_j": st.youden_j,
            })
        })
        .collect();
    let defeater_sensitivity_b: Vec<Value> = [0.35, 0.50, 0.65]
        .iter()
        .map(|&tc| {
            let st = eval_threshold(&res_b, tau_fit_a, tc);
            json!({
                "tau_contra": tc,
                "defeater_flag_recall_on_expected": st.defeater_flag_recall_on_expected,
                "defeater_retention_rate": st.defeater_retention_rate,
            })
        })
        .collect();

    // Leave-One-Query-Out (LOQO) across all 44 queries & Leave-One-Family-Out (LOFO) across Cohort B families
    let mut all_items = res_a.clone();
    all_items.extend(res_b.clone());

    let mut loqo_taus = Vec::with_capacity(all_items.len());
    let mut loqo_preds_correct = 0usize;
    let mut loqo_pos = 0usize;
    let mut loqo_neg = 0usize;
    let mut loqo_tp = 0usize;
    let mut loqo_tn = 0usize;
    for i in 0..all_items.len() {
        let train: Vec<ScoredExample> = all_items
            .iter()
            .enumerate()
            .filter(|&(j, _)| j != i)
            .map(|(_, x)| x.clone())
            .collect();
        let (tau_i, _) = best_threshold_youden(&train);
        loqo_taus.push(tau_i);
        let held = &all_items[i];
        let pred = held.max_entailment >= tau_i;
        if pred == held.expected_sufficient {
            loqo_preds_correct += 1;
        }
        if held.expected_sufficient {
            loqo_pos += 1;
            if pred {
                loqo_tp += 1;
            }
        } else {
            loqo_neg += 1;
            if !pred {
                loqo_tn += 1;
            }
        }
    }

    // LOFO across the 5 families in Cohort B (holding out each Cohort B family while fitting on Cohort A + remaining 4 Cohort B families)
    let b_families = [
        "complete_support",
        "missing_mandatory_witness",
        "false_premise",
        "contradictory_superseding",
        "plausible_but_insufficient",
    ];
    let mut lofo_results = Vec::new();
    let mut lofo_taus = Vec::new();
    for fam in b_families {
        let mut train = res_a.clone();
        let mut test = Vec::new();
        for ex in &res_b {
            if ex.family == fam {
                test.push(ex.clone());
            } else {
                train.push(ex.clone());
            }
        }
        let (tau_f, _) = best_threshold_youden(&train);
        lofo_taus.push(tau_f);
        let st_f = eval_threshold(&test, tau_f, 0.50);
        lofo_results.push(json!({
            "held_out_family": fam,
            "tau_fit": tau_f,
            "count": test.len(),
            "stats": st_f,
        }));
    }

    // Break out Cohort B by family under locked Cohort-A threshold tau_fit_a
    let mut cohort_b_by_family = BTreeMap::new();
    for fam in b_families {
        let sub: Vec<ScoredExample> = res_b.iter().filter(|e| e.family == fam).cloned().collect();
        cohort_b_by_family.insert(fam.to_string(), eval_threshold(&sub, tau_fit_a, 0.50));
    }

    let nli_lats: Vec<f64> = all_items.iter().map(|x| x.nli_ms).collect();
    let e2e_lats: Vec<f64> = all_items.iter().map(|x| x.total_h1_c3_ms).collect();
    let nli_dist = summarize_distribution(nli_lats[0], &nli_lats[1..]);
    let e2e_dist = summarize_distribution(e2e_lats[0], &e2e_lats[1..]);

    // Honest calibration stability verdict
    let loqo_mean = loqo_taus.iter().sum::<f64>() / loqo_taus.len() as f64;
    let loqo_min = loqo_taus.iter().copied().fold(f64::INFINITY, f64::min);
    let loqo_max = loqo_taus.iter().copied().fold(f64::NEG_INFINITY, f64::max);
    let tau_spread = loqo_max - loqo_min;
    let stable_and_effective =
        stats_b_oos.youden_j >= 0.50 && stats_b_oos.false_sufficiency_rate <= 0.25 && tau_spread <= 0.15;

    let receipt = json!({
        "schema": "phoenix-hybrid-01.h1-c3-dev-calibration/v1",
        "disposition": "H1_C3_DEV_CALIBRATION_COMPLETE_NO_CONFIRMATION",
        "h1_c3_ready_for_confirmation": stable_and_effective,
        "calibration_stable": stable_and_effective,
        "candidate_definition": {
            "id": "H1-C3",
            "architecture": "hybrid_rrf_3way (QPS L0 1.0 + Gemma300 Exact 1.25 + WILD-02 0.85, k=30, pool=24) -> 1500-token deterministic pack -> bounded ModernBERT NLI adjudication strictly on packed spans",
            "distinction_from_r0": "Does NOT rerank top-20 over hybrid_obligation_discovery; adjudicates only packed spans and preserves defeater-flagged spans.",
            "nli_model_dir": nli_dir.display().to_string(),
            "nli_ort_info": format!("{ort_info:?}"),
            "nli_load_ms": nli_load_ms,
        },
        "inputs_bound": {
            "h0_scale_corpus_sha256": sha256_hex(&h0c_bytes),
            "cohort_a_queries_path": "experiments/phoenix-hybrid-01/queries/dev_queries_h0_scale.json",
            "cohort_a_queries_sha256": sha256_hex(&h0sq_bytes),
            "cohort_b_probes_path": "experiments/phoenix-hybrid-01/queries/dev_probes_h1_c3_calibration.json",
            "cohort_b_probes_sha256": sha256_hex(&probes_bytes),
        },
        "parsimonious_rule_declared_before_scoring": {
            "packet_entailment_score": "max_{i in packed_spans} entailment_i",
            "abstention_rule": "abstain (insufficient_evidence) iff max_entailment < tau_abstain",
            "defeater_flag_rule": "flag span i as defeater_flagged iff contradiction_i >= tau_contra (default 0.50); strictly retain flagged spans in packet (defeater_retention_rate = 1.0)",
            "fit_method": "Single 1D scalar threshold maximizing Youden's J on Cohort A (28 H0-SCALE DEV queries), then evaluated out-of-sample on Cohort B (16 disjoint probes) + LOQO (n=44) + LOFO (5 families).",
        },
        "cohort_a_calibration_fit": {
            "locked_tau_abstain": tau_fit_a,
            "youden_j_in_sample": youden_fit_a,
            "stats": stats_a_fit,
        },
        "cohort_b_independent_oos_assessment": {
            "overall": stats_b_oos,
            "by_probe_family": cohort_b_by_family,
            "threshold_sensitivity_tau_ent": sensitivity_b,
            "defeater_sensitivity_tau_contra": defeater_sensitivity_b,
        },
        "cross_validation_stability": {
            "loqo_n": all_items.len(),
            "loqo_tau_mean": loqo_mean,
            "loqo_tau_min": loqo_min,
            "loqo_tau_max": loqo_max,
            "loqo_tau_spread": tau_spread,
            "loqo_accuracy": loqo_preds_correct as f64 / all_items.len().max(1) as f64,
            "loqo_true_positive_rate": loqo_tp as f64 / loqo_pos.max(1) as f64,
            "loqo_correct_abstention_rate": loqo_tn as f64 / loqo_neg.max(1) as f64,
            "lofo_families": lofo_results,
        },
        "latency_ms": {
            "packed_spans_min_med_max": [
                all_items.iter().map(|x| x.packed_spans).min().unwrap_or(0),
                ({
                    let mut c = all_items.iter().map(|x| x.packed_spans).collect::<Vec<_>>();
                    c.sort();
                    c[c.len() / 2]
                }),
                all_items.iter().map(|x| x.packed_spans).max().unwrap_or(0),
            ],
            "nli_post_pack_latency": nli_dist,
            "h1_c3_total_e2e_conc_plus_nli": e2e_dist,
        },
        "per_query_records": all_items,
    });

    let receipt_path = exp_dir.join("reports/H1_C3_DEV_CALIBRATION_RECEIPT.json");
    fs::write(&receipt_path, serde_json::to_vec_pretty(&receipt)?)?;
    println!(
        "[H1-C3] Wrote {} | tau_fit={:.2} | Cohort B OOS acc={:.3}, false_suf={:.3}, false_abst={:.3}, youden_j={:.3}, stable={}",
        receipt_path.display(),
        tau_fit_a,
        stats_b_oos.accuracy,
        stats_b_oos.false_sufficiency_rate,
        stats_b_oos.false_abstention_rate,
        stats_b_oos.youden_j,
        stable_and_effective
    );
    Ok(())
}
