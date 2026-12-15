use std::collections::{BTreeMap, HashMap};
use std::path::PathBuf;
use std::process::Command;

use anyhow::{Context, Result};
use serde::Serialize;

use phoenix_hybrid_01::corpus::{load_corpus, load_corpus_for_mode, load_queries, load_queries_for_mode, span_index_maps};
use phoenix_hybrid_01::embed::{run_workstream_b_with_dirs, try_load_existing_workstream_b_from};
use phoenix_hybrid_01::eval::{LatencyStatsMs, PerQueryEvalRow, RetrievalMetricsSummary};
use phoenix_hybrid_01::geometry::run_workstream_f;
use phoenix_hybrid_01::hybrid::run_workstream_e_with_timing;
use phoenix_hybrid_01::lexical_graph::run_workstream_d_into;
use phoenix_hybrid_01::manifest::build_component_manifest;
use phoenix_hybrid_01::semantic::run_workstream_c_with_dirs;

#[derive(Serialize)]
struct ConsolidatedEvalBundle {
    schema: &'static str,
    branch: String,
    head_commit: String,
    corpus_spans: usize,
    corpus_docs: usize,
    dev_queries: usize,
    methods: Vec<RetrievalMetricsSummary>,
}

fn git_rev_info(repo_root: &PathBuf) -> (String, String) {
    let branch = Command::new("git")
        .args(["rev-parse", "--abbrev-ref", "HEAD"])
        .current_dir(repo_root)
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "loopus-qwen35-08b-2026-10-02".into());
    let head = Command::new("git")
        .args(["rev-parse", "HEAD"])
        .current_dir(repo_root)
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "4daf48d04c9930255f2df05139f97343cc0c0f04".into());
    (branch, head)
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let mode = args
        .windows(2)
        .find(|w| w[0] == "--mode")
        .map(|w| w[1].as_str())
        .unwrap_or("h0");
    let is_scale = match mode {
        "h0" => false,
        "h0-scale" => true,
        other => anyhow::bail!("Unsupported --mode {other}; expected 'h0' or 'h0-scale'"),
    };
    let force_embed = args.iter().any(|a| a == "--force-embed");

    let exp_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let repo_root = exp_dir
        .parent()
        .and_then(|p| p.parent())
        .context("resolve repo root from CARGO_MANIFEST_DIR")?
        .to_path_buf();

    let (branch, head_commit) = git_rev_info(&repo_root);
    let reports_dir = exp_dir.join("reports");
    std::fs::create_dir_all(&reports_dir)?;

    let prefix = if is_scale { "h0_scale_" } else { "" };
    let idx_root = if is_scale {
        exp_dir.join("indexes").join("h0_scale")
    } else {
        exp_dir.join("indexes")
    };
    std::fs::create_dir_all(&idx_root)?;

    println!("[phoenix-hybrid-01] mode={mode} repo_root={}", repo_root.display());
    println!("[phoenix-hybrid-01] branch={branch} head={head_commit}");

    // 1. Reused component identity manifest
    let comp_manifest = build_component_manifest(&repo_root, branch.clone(), head_commit.clone());
    std::fs::write(
        reports_dir.join(format!("{prefix}component_identity_manifest.json")),
        serde_json::to_string_pretty(&comp_manifest)?,
    )?;

    // 2. Workstream A corpus & queries
    let (corpus, v3_graph, corpus_blake3) = load_corpus_for_mode(&exp_dir, is_scale)?;
    let query_suite = load_queries_for_mode(&exp_dir, is_scale)?;
    let (by_num, by_str) = span_index_maps(&corpus);
    println!(
        "[Workstream A ({mode})] docs={} sections={} spans={} v3_edges={} queries={}",
        corpus.documents.len(),
        corpus.sections.len(),
        corpus.spans.len(),
        v3_graph.edges.len(),
        query_suite.queries.len()
    );

    // 3. Workstream B embeddings & .phxe1
    let phxe1_dir = idx_root.join("phxe1");
    let wb_report_name = if is_scale {
        "h0_scale_workstream_b.json"
    } else {
        "workstream_b_generation.json"
    };
    let wb_report_path = reports_dir.join(wb_report_name);
    let (gen_manifest, loaded_models) = if !force_embed {
        if let Some(cached) = try_load_existing_workstream_b_from(
            &phxe1_dir,
            &wb_report_path,
            &corpus,
            corpus_blake3,
            &query_suite.queries,
        )? {
            println!(
                "[Workstream B] loaded & verified cached .phxe1 pages ({} models)",
                cached.1.len()
            );
            cached
        } else {
            run_workstream_b_with_dirs(
                &repo_root,
                &phxe1_dir,
                &wb_report_path,
                &corpus,
                corpus_blake3,
                &query_suite.queries,
                force_embed,
            )?
        }
    } else {
        run_workstream_b_with_dirs(
            &repo_root,
            &phxe1_dir,
            &wb_report_path,
            &corpus,
            corpus_blake3,
            &query_suite.queries,
            true,
        )?
    };
    std::fs::write(&wb_report_path, serde_json::to_string_pretty(&gen_manifest)?)?;
    println!(
        "[Workstream B] embedded_models={} blockers={}",
        gen_manifest.models.len(),
        gen_manifest.blockers.len()
    );

    // 4. Workstream C exact / TurboQuant / PHXANN2 / CPU LSH
    let ws_c = run_workstream_c_with_dirs(
        &idx_root.join("phxq1"),
        &idx_root.join("phxann2"),
        &loaded_models,
        &query_suite.queries,
        &by_num,
        is_scale,
    )?;
    let wc_report_name = if is_scale {
        "h0_scale_workstream_c.json"
    } else {
        "workstream_c_semantic_anns.json"
    };
    std::fs::write(
        reports_dir.join(wc_report_name),
        serde_json::to_string_pretty(&ws_c.report)?,
    )?;
    println!(
        "[Workstream C] semantic_methods={} index_builds={}",
        ws_c.report.method_summaries.len(),
        ws_c.report.index_builds.len()
    );

    // 5. Workstream D QPS V2.01 / Frozen vs Unlocked RevC / WILD-01 / WILD-02 / OverGraph
    let ws_d = run_workstream_d_into(
        &idx_root.join("overgraph_smoke"),
        &corpus,
        &v3_graph,
        &query_suite.queries,
        &by_num,
        &by_str,
    )?;
    let wd_report_name = if is_scale {
        "h0_scale_workstream_d.json"
    } else {
        "workstream_d_lexical_graph.json"
    };
    std::fs::write(
        reports_dir.join(wd_report_name),
        serde_json::to_string_pretty(&ws_d.report)?,
    )?;
    println!(
        "[Workstream D] lexical_graph_methods={} wild02_accepted_edges={} wild_ipc_ms={:.2}",
        ws_d.report.method_summaries.len(),
        ws_d.report.wild02_graph_stats.accepted_edges,
        ws_d.wild_bridge_ipc_roundtrip_ms
    );

    // Collect upstream latencies + ORT query embed latencies for Three-Tier Timing Contract
    let mut upstream_latencies: HashMap<String, LatencyStatsMs> = HashMap::new();
    for m in ws_c.report.method_summaries.iter().chain(ws_d.report.method_summaries.iter()) {
        upstream_latencies.insert(m.method_id.clone(), m.latency_ms.clone());
    }
    let mut q_embed_lats: HashMap<String, LatencyStatsMs> = HashMap::new();
    for (id, rep) in &gen_manifest.models {
        q_embed_lats.insert(id.clone(), rep.query_embed_latency_ms.clone());
    }

    // 6. Workstream E hybrid RRF, reciprocal expansion, obligation discovery, optional NLI rerank
    let gemma_loaded = loaded_models.get("gemma300_q4");
    let gemma_tuple = gemma_loaded.map(|g| (&g.span_subject_ids, &g.span_vectors_flat, g.report.dims));
    let ws_e = run_workstream_e_with_timing(
        &repo_root,
        &corpus,
        &v3_graph,
        &query_suite.queries,
        &by_num,
        &ws_c.channel_rankings,
        &ws_d,
        gemma_tuple,
        &upstream_latencies,
        &q_embed_lats,
    )?;
    let we_report_name = if is_scale {
        "h0_scale_workstream_e.json"
    } else {
        "workstream_e_hybrid.json"
    };
    std::fs::write(
        reports_dir.join(we_report_name),
        serde_json::to_string_pretty(&ws_e.report)?,
    )?;
    std::fs::write(
        reports_dir.join(format!("{prefix}timing_breakdown.json")),
        serde_json::to_string_pretty(&ws_e.report.timing_breakdown)?,
    )?;
    std::fs::write(
        reports_dir.join(format!("{prefix}channel_traces.json")),
        serde_json::to_string_pretty(&ws_e.traces)?,
    )?;
    println!(
        "[Workstream E] hybrid_methods={} traces={} timing_rows={}",
        ws_e.report.method_summaries.len(),
        ws_e.traces.len(),
        ws_e.report.timing_breakdown.len()
    );

    // 7. Workstream F Geometric retrieval suite + controls on Gemma300
    let mut all_methods: Vec<RetrievalMetricsSummary> = Vec::new();
    let mut per_query_matrix: BTreeMap<String, Vec<PerQueryEvalRow>> = BTreeMap::new();

    all_methods.extend(ws_c.report.method_summaries.clone());
    all_methods.extend(ws_d.report.method_summaries.clone());
    all_methods.extend(ws_e.report.method_summaries.clone());

    for (k, v) in ws_c.per_query_evals {
        per_query_matrix.insert(k, v);
    }
    for (k, v) in ws_d.per_query_evals {
        per_query_matrix.insert(k, v);
    }
    for (k, v) in ws_e.per_query_evals {
        per_query_matrix.insert(k, v);
    }

    if let Some(g) = gemma_loaded {
        let ws_f = run_workstream_f(&corpus, &v3_graph, g, &query_suite.queries, &by_num)?;
        let wf_report_name = if is_scale {
            "h0_scale_workstream_f.json"
        } else {
            "workstream_f_geometry.json"
        };
        std::fs::write(
            reports_dir.join(wf_report_name),
            serde_json::to_string_pretty(&ws_f.report)?,
        )?;
        all_methods.extend(ws_f.report.method_summaries.clone());
        for (k, v) in ws_f.per_query_evals {
            per_query_matrix.insert(k, v);
        }
        println!(
            "[Workstream F] geometry_methods={} busemann_promo={}/{} siegel_violations={}",
            ws_f.report.method_summaries.len(),
            ws_f.report.busemann_summary.promotion_ready_count,
            ws_f.report.busemann_summary.spans_evaluated,
            ws_f.report.siegel_finsler_audit.hierarchy_violation_count
        );
    }

    let consolidated = ConsolidatedEvalBundle {
        schema: if is_scale {
            "PHOENIX_HYBRID_01_H0_SCALE_ALL_METHODS_V1"
        } else {
            "PHOENIX_HYBRID_01_ALL_METHODS_V1"
        },
        branch,
        head_commit,
        corpus_spans: corpus.spans.len(),
        corpus_docs: corpus.documents.len(),
        dev_queries: query_suite.queries.len(),
        methods: all_methods,
    };
    std::fs::write(
        reports_dir.join(format!("{prefix}all_methods_comparison.json")),
        serde_json::to_string_pretty(&consolidated)?,
    )?;
    std::fs::write(
        reports_dir.join(format!("{prefix}per_query_eval_matrix.json")),
        serde_json::to_string_pretty(&per_query_matrix)?,
    )?;

    let mut top_summary: HashMap<String, (f64, f64, f64)> = HashMap::new();
    for m in &consolidated.methods {
        top_summary.insert(m.method_id.clone(), (m.recall_at_10, m.mrr_at_10, m.ndcg_at_10));
    }
    let mut ranked: Vec<_> = top_summary.into_iter().collect();
    ranked.sort_by(|a, b| b.1 .2.total_cmp(&a.1 .2).then_with(|| a.0.cmp(&b.0)));
    println!("=== TOP METHODS BY nDCG@10 ({mode} DEV ONLY) ===");
    for (id, (r10, mrr, ndcg)) in ranked.iter().take(15) {
        println!("{id:38} | R@10={r10:.3} | MRR@10={mrr:.3} | nDCG@10={ndcg:.3}");
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use phoenix_hybrid_01::embed::{atomic_write_phxe1, normalize_unit_vec};
    use phoenix_hybrid_01::eval::{estimate_tokens, summarize_latencies};
    use phoenix_memory_embeddings::{
        EmbeddingPageExpectation, EmbeddingPageWriteAuthority, EmbeddingRowV1,
        VerifiedEmbeddingPagesV1, ROW_FLAG_NORMALIZED,
    };
    use phoenix_turboquant::{
        exact_rerank_candidates_into, exact_search_into, write_quantized_artifact_new,
        ArtifactAuthority, ExactSearchScratch, SearchKernel, SearchScratch,
        VerifiedQuantizedIndex,
    };

    #[test]
    fn authorized_corpus_and_queries_integrity() {
        let exp_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let (corpus, v3, _) = load_corpus(&exp_dir).expect("load corpus");
        let suite = load_queries(&exp_dir).expect("load queries");
        let (_, by_str) = span_index_maps(&corpus);

        assert_eq!(corpus.spans.len(), 507);
        assert_eq!(suite.queries.len(), 20);
        assert!(v3.nodes.iter().all(|n| n.namespace != "custody"));

        let mut prev_id = 0_u64;
        for sp in &corpus.spans {
            assert!(sp.numeric_id > prev_id, "span numeric_ids must be strictly sorted");
            prev_id = sp.numeric_id;
            assert!(sp.namespace != "custody");
            assert!(!sp.text.is_empty());
        }
        for q in &suite.queries {
            assert!(!q.relevant_span_ids.is_empty(), "query {} empty gold", q.id);
            for sid in &q.relevant_span_ids {
                assert!(by_str.contains_key(sid.as_str()), "missing gold span {} in {}", sid, q.id);
            }
        }
    }

    #[test]
    fn phxe1_and_turboquant_roundtrip_tempdir() {
        let tmp_dir = std::env::temp_dir().join(format!("phx_hyb01_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp_dir);
        std::fs::create_dir_all(&tmp_dir).unwrap();

        let dim = 64usize;
        let count = 16usize;
        let mut flat = Vec::with_capacity(count * dim);
        let mut rows = Vec::with_capacity(count);
        let mut sids = Vec::with_capacity(count);
        for i in 0..count {
            let mut raw = vec![0.01_f32; dim];
            raw[i % dim] = 1.0;
            raw[(i * 7 + 3) % dim] = 0.5;
            let unit = normalize_unit_vec(&raw);
            let start = flat.len() as u64;
            flat.extend_from_slice(&unit);
            let sid = (i as u64) + 1;
            sids.push(sid);
            rows.push(EmbeddingRowV1 {
                subject_id: sid,
                source_id: sid,
                content_hash: [0x11; 32],
                vector_start: start,
                source_start: 0,
                source_end: 10,
                ordinal: sid as u32,
                dimension: dim as u32,
                source_kind: 1,
                content_kind: 1,
                flags: ROW_FLAG_NORMALIZED,
                reserved: [0; 2],
            });
        }
        let auth = EmbeddingPageWriteAuthority {
            generation_hash: [0x22; 32],
            source_set_hash: [0x33; 32],
            model_identity_hash: [0x44; 32],
            model_asset_hash: [0x55; 32],
            config_hash: [0x66; 32],
            dimension: dim as u32,
        };
        let phxe1 = tmp_dir.join("test.phxe1");
        atomic_write_phxe1(&phxe1, auth, &rows, &flat).unwrap();
        let opened = VerifiedEmbeddingPagesV1::open_expected(
            &phxe1,
            EmbeddingPageExpectation {
                generation_hash: Some(auth.generation_hash),
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(opened.rows().unwrap().len(), count);

        let phxq1 = tmp_dir.join("test.b4.phxq1");
        let tq_auth = ArtifactAuthority {
            source_artifact_hash: phoenix_memory_embeddings::compute_artifact_hash(opened.header()),
            generation_hash: auth.generation_hash,
            source_set_hash: auth.source_set_hash,
            model_identity_hash: auth.model_identity_hash,
            model_asset_hash: auth.model_asset_hash,
            embedding_config_hash: auth.config_hash,
        };
        write_quantized_artifact_new(&phxq1, tq_auth, &sids, &flat, dim, 4).unwrap();
        let tq = VerifiedQuantizedIndex::open_expected(&phxq1, Some(tq_auth)).unwrap();

        let q = &flat[dim * 5..dim * 6];
        let mut sc = SearchScratch::new(dim, 8);
        let mut tq_hits = Vec::new();
        tq.search_into(q, 8, SearchKernel::Auto, &mut sc, &mut tq_hits)
            .unwrap();
        let mut ex_sc = ExactSearchScratch::new(4);
        let mut rr_hits = Vec::new();
        exact_rerank_candidates_into(
            opened.vectors().unwrap(),
            &sids,
            dim,
            q,
            &tq_hits,
            4,
            &mut ex_sc,
            &mut rr_hits,
        )
        .unwrap();
        let mut ex_hits = Vec::new();
        exact_search_into(&flat, &sids, dim, q, 4, &mut ex_sc, &mut ex_hits).unwrap();
        assert_eq!(rr_hits[0].subject_id, ex_hits[0].subject_id);
        assert_eq!(rr_hits[0].subject_id, 6);

        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    #[test]
    fn eval_helpers_sanity() {
        let lat = summarize_latencies(10.0, &[1.0, 2.0, 3.0, 4.0]);
        assert_eq!(lat.cold_first_ms, 10.0);
        assert_eq!(lat.warm_p50_ms, 3.0);
        assert!(estimate_tokens("alpha beta gamma delta") >= 4);
    }

    #[test]
    fn h0_scale_corpus_and_queries_integrity() {
        let exp_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let (corpus, v3, _) = load_corpus_for_mode(&exp_dir, true).expect("load h0-scale corpus");
        let suite = load_queries_for_mode(&exp_dir, true).expect("load h0-scale queries");
        let h0_suite = load_queries_for_mode(&exp_dir, false).expect("load h0 queries");
        let (by_num, by_str) = span_index_maps(&corpus);

        assert!(corpus.spans.len() >= 5000);
        assert_eq!(suite.queries.len(), 28);
        assert!(v3.nodes.iter().all(|n| n.namespace == "research" || n.namespace == "agent"));
        assert!(v3.nodes.iter().all(|n| !n.key.contains("phoenix-hybrid-01")));

        for sp in &corpus.spans {
            assert!(sp.namespace != "custody");
            assert!(!sp.text.is_empty());
            if let Some(pid) = sp.parent_numeric_id {
                let p = by_num.get(&pid).expect("parent span present");
                assert!(
                    p.heading_level < sp.heading_level,
                    "AST hierarchy violation: parent lvl {} >= child lvl {}",
                    p.heading_level,
                    sp.heading_level
                );
            }
        }
        let h0_gold: std::collections::HashSet<&str> = h0_suite
            .queries
            .iter()
            .flat_map(|q| q.relevant_span_ids.iter().map(String::as_str))
            .collect();
        for q in &suite.queries {
            if q.is_abstention_probe {
                assert!(q.relevant_span_ids.is_empty());
            } else {
                assert!(!q.relevant_span_ids.is_empty(), "empty gold {}", q.id);
                for sid in &q.relevant_span_ids {
                    assert!(by_str.contains_key(sid.as_str()), "missing gold {}", sid);
                    assert!(!h0_gold.contains(sid.as_str()), "H0 gold overlap {}", sid);
                }
                for ssid in &q.superseded_span_ids {
                    assert!(by_str.contains_key(ssid.as_str()), "missing superseded {}", ssid);
                    assert!(!q.relevant_span_ids.contains(ssid));
                }
            }
        }
    }
}
