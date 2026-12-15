use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Context, Result};
use serde_json::json;

use crate::{current_rss_bytes, dir_size_bytes};
use kammi_hybrid_runtime::binary_persist::{CORPUS_BIN_FILE, QPS_FEED_BIN_FILE, WILD02_BIN_FILE};
use kammi_hybrid_runtime::corpus::{
    build_snapshot_from_sqlite, normalize_revision_stem, normalize_revision_stem_v2, sha256_hex,
};
use kammi_hybrid_runtime::embed_lifecycle::{
    compute_embed_reuse_key, inspect_gemma_contract, ReusePool,
};
use kammi_hybrid_runtime::eval_metrics::{
    check_packet_containment, evaluate_packets_with_warm, resolve_gold_ids_for_generation,
    summarize_distribution, DiagnosticQuery,
};
use kammi_hybrid_runtime::generation::GenerationStore;
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{
    retrieve_packet, ExecutionMode, RetrievalBackend, RetrievalPacket,
};
use kammi_hybrid_runtime::service::{HybridSearchRequest, LazyHybridRuntime};

#[derive(serde::Deserialize)]
struct H0ScaleCorpusPartial {
    documents: Vec<H0ScaleDocPartial>,
    spans: Vec<H0ScaleSpanPartial>,
}

#[derive(serde::Deserialize)]
struct H0ScaleDocPartial {
    source_uri: String,
    #[serde(default)]
    revision_group_id: Option<String>,
}

#[derive(serde::Deserialize)]
struct H0ScaleSpanPartial {
    span_id: String,
    source_uri: String,
    content_sha256: String,
    start_byte: usize,
    end_byte: usize,
    text: String,
}

#[derive(serde::Deserialize)]
struct QueryFile {
    queries: Vec<DiagnosticQuery>,
}

fn infer_campaign_for_uri(uri: &str) -> String {
    let norm = uri.replace('\\', "/");
    let mut parts = norm.split('/');
    let root = parts.next().unwrap_or("lab");
    if root == "experiments" {
        parts.next().unwrap_or("experiments").to_string()
    } else {
        root.to_string()
    }
}

pub fn run_b2_suite() -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA env missing")?;
    let sqlite_path = PathBuf::from(&local_app).join("KammiLinkV01/library_index.sqlite");
    let b1_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b1");
    let b2_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b2");
    let out_dir = repo_root.join("docs/fob-01");
    fs::create_dir_all(&out_dir)?;

    let model_root = PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX");
    let (contract, embedder, model_load_ms) = inspect_gemma_contract(&model_root)?;
    println!(
        "[B2] Loaded {} ({} dims, load={:.1} ms)",
        contract.model_id, contract.dims, model_load_ms
    );

    // 1. Export current authorized SQLite snapshot (keeping B1 eligibility policy unchanged for parity)
    let policy = AccessPolicy::default();
    let revocations = RevocationList::default();
    let t_corp = Instant::now();
    let (snapshot, exclusions) =
        build_snapshot_from_sqlite(&sqlite_path, &repo_root, &policy, &revocations)?;
    let corpus_export_ms = t_corp.elapsed().as_secs_f64() * 1000.0;

    // 2. Build/publish B2 binary-persisted generation reusing B1's verified .phxe1 vectors
    let mut pool = ReusePool::default();
    let b1_phxe1 = b1_store_dir.join("generations/gen-0001-live-library/gemma300_q4.spans.phxe1");
    let b1_json = b1_store_dir.join("generations/gen-0001-live-library/corpus_snapshot.json");
    if b1_phxe1.is_file() && b1_json.is_file() {
        let b1_store = GenerationStore::new(&b1_store_dir);
        if let Ok(b1_loaded) = b1_store.open_generation("gen-0001-live-library") {
            let b1_vecs = b1_loaded.spans_phxe1.vectors()?;
            let b1_dims = b1_loaded.manifest.embedding_contract.dims;
            for (i, sp) in b1_loaded.snapshot.spans.iter().enumerate() {
                let s = i * b1_dims;
                let e = s + b1_dims;
                if e <= b1_vecs.len() {
                    let key = compute_embed_reuse_key(&contract, &sp.text);
                    pool.vectors_by_reuse_key.insert(key, b1_vecs[s..e].to_vec());
                }
            }
            pool.sources_used.push(b1_phxe1.display().to_string());
        }
    }

    let b2_store = GenerationStore::new(&b2_store_dir);
    let cleaned_staging = b2_store.cleanup_stale_staging_dirs()?;
    let b2_gen_id = "gen-0002-b2-binary";
    let b2_manifest = b2_store.build_and_publish_generation(
        b2_gen_id,
        &snapshot,
        &exclusions,
        &contract,
        Some(&embedder),
        model_load_ms,
        &pool,
        false,
    )?;

    // 3. Benchmark generation load speed: B1 legacy rebuild vs B2 binary mmap+blake3 open (cold & warm)
    let b1_store = GenerationStore::new(&b1_store_dir);
    let b1_loaded = b1_store.open_generation("gen-0001-live-library")?;
    let b2_cold_loaded = b2_store.open_current()?;
    let mut b2_warm_open_ms = Vec::new();
    for _ in 0..5 {
        let g = b2_store.open_current()?;
        b2_warm_open_ms.push(g.open_timings.total_open_ms);
    }
    let b2_warm_open_dist =
        summarize_distribution(b2_cold_loaded.open_timings.total_open_ms, &b2_warm_open_ms);
    println!(
        "[B2.3] Generation load: B1 legacy={:.1} ms -> B2 binary cold={:.1} ms warm_p50={:.1} ms (wild02={:.1} ms, qps={:.1} ms)",
        b1_loaded.open_timings.total_open_ms,
        b2_cold_loaded.open_timings.total_open_ms,
        b2_warm_open_dist.warm_p50_ms,
        b2_cold_loaded.open_timings.wild02_load_ms,
        b2_cold_loaded.open_timings.qps_load_ms,
    );

    // 4. Load DEV H0-SCALE queries & verify exact parity between B1 legacy-built QPS/Wild02 and B2 binary-loaded QPS/Wild02
    let h0_scale_corpus_path =
        repo_root.join("experiments/phoenix-hybrid-01/corpus/h0_scale_corpus.json");
    let h0_scale: H0ScaleCorpusPartial =
        serde_json::from_slice(&fs::read(&h0_scale_corpus_path)?)?;
    let mut old_span_map = HashMap::new();
    for sp in &h0_scale.spans {
        old_span_map.insert(
            sp.span_id.clone(),
            (
                sp.source_uri.clone(),
                sp.content_sha256.clone(),
                sp.start_byte,
                sp.end_byte,
                sp.text.clone(),
            ),
        );
    }
    let q_file: QueryFile = serde_json::from_slice(&fs::read(
        repo_root.join("experiments/phoenix-hybrid-01/queries/dev_queries_h0_scale.json"),
    )?)?;
    let queries = q_file.queries;
    let mut resolved_gold_by_qid = BTreeMap::new();
    for q in &queries {
        if !q.is_abstention_probe {
            resolved_gold_by_qid.insert(
                q.id.clone(),
                resolve_gold_ids_for_generation(q, &old_span_map, &b2_cold_loaded.snapshot.spans),
            );
        }
    }

    let check_binary_channel_parity = |backend: RetrievalBackend| -> Result<(usize, f64)> {
        let mut exact_matches = 0usize;
        let mut max_score_diff = 0.0_f64;
        for q in &queries {
            let p_b1 = retrieve_packet(
                &b1_loaded,
                backend,
                ExecutionMode::Sequential,
                &q.text,
                None,
                None,
                &policy,
                &revocations,
            )?;
            let p_b2 = retrieve_packet(
                &b2_cold_loaded,
                backend,
                ExecutionMode::Sequential,
                &q.text,
                None,
                None,
                &policy,
                &revocations,
            )?;
            let ids1: Vec<&str> = p_b1
                .pool_candidates
                .iter()
                .take(10)
                .map(|h| h.span_id.as_str())
                .collect();
            let ids2: Vec<&str> = p_b2
                .pool_candidates
                .iter()
                .take(10)
                .map(|h| h.span_id.as_str())
                .collect();
            if ids1 == ids2 {
                exact_matches += 1;
            }
            for (a, b) in p_b1.pool_candidates.iter().zip(p_b2.pool_candidates.iter()) {
                max_score_diff = max_score_diff.max((a.final_score - b.final_score).abs());
            }
        }
        Ok((exact_matches, max_score_diff))
    };
    let (qps_bin_match, qps_score_diff) = check_binary_channel_parity(RetrievalBackend::QpsL0)?;
    let (w2_bin_match, w2_score_diff) = check_binary_channel_parity(RetrievalBackend::Wild02)?;

    // 5. Reconciled per-invocation containment benchmarks over matched warm populations
    let run_bench_matched = |label: &str,
                             backend: RetrievalBackend,
                             mode: ExecutionMode|
     -> Result<(
        BTreeMap<String, RetrievalPacket>,
        Vec<RetrievalPacket>,
        kammi_hybrid_runtime::eval_metrics::DiagnosticEvalReport,
    )> {
        let mut first_packets = BTreeMap::new();
        let mut warm_packets = Vec::new();
        let mut cold_ms = 0.0;
        let mut warm_ms = Vec::new();
        for sweep in 0..3 {
            for (qi, q) in queries.iter().enumerate() {
                let pkt = retrieve_packet(
                    &b2_cold_loaded,
                    backend,
                    mode,
                    &q.text,
                    Some(&embedder),
                    None,
                    &policy,
                    &revocations,
                )?;
                let (ok, sdiff, qdiff, cdiff) = check_packet_containment(&pkt);
                if !ok {
                    anyhow::bail!(
                        "Per-invocation timer containment failed on {label}/{}: stage={sdiff:.3} seq={qdiff:.3} conc={cdiff:.3}",
                        q.id
                    );
                }
                let dt = pkt.timing.t_e2e_wall_ms;
                if sweep == 0 && qi == 0 {
                    cold_ms = dt;
                } else if sweep > 0 {
                    warm_ms.push(dt);
                    warm_packets.push(pkt.clone());
                }
                if sweep == 0 {
                    first_packets.insert(q.id.clone(), pkt);
                }
            }
        }
        let wall_dist = summarize_distribution(cold_ms, &warm_ms);
        let rep = evaluate_packets_with_warm(
            label,
            match mode {
                ExecutionMode::Sequential => "sequential",
                ExecutionMode::Concurrent => "concurrent",
            },
            &queries,
            &resolved_gold_by_qid,
            &first_packets,
            Some(&warm_packets),
            wall_dist,
            None,
        );
        Ok((first_packets, warm_packets, rep))
    };

    let (_pqps, _wqps, rep_qps) =
        run_bench_matched("qps_l0", RetrievalBackend::QpsL0, ExecutionMode::Sequential)?;
    let (_pdex, _wdex, rep_dense_ex) = run_bench_matched(
        "exact_gemma300_q4",
        RetrievalBackend::ExactGemma300Q4,
        ExecutionMode::Sequential,
    )?;
    let (_pw2, _ww2, rep_w2) =
        run_bench_matched("wild02", RetrievalBackend::Wild02, ExecutionMode::Sequential)?;
    let (pkts_ex_seq, _wexseq, rep_ex_seq) = run_bench_matched(
        "hybrid_rrf_3way_exact",
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Sequential,
    )?;
    let (pkts_ex_conc, _wexconc, rep_ex_conc) = run_bench_matched(
        "hybrid_rrf_3way_exact",
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Concurrent,
    )?;
    let (pkts_tq4_seq, _wtq4seq, mut rep_tq4_seq) = run_bench_matched(
        "hybrid_rrf_3way_tq4_rerank64",
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Sequential,
    )?;
    let (pkts_tq4_conc, _wtq4conc, mut rep_tq4_conc) = run_bench_matched(
        "hybrid_rrf_3way_tq4_rerank64",
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Concurrent,
    )?;
    let (pkts_tq2_conc, _wtq2conc, mut rep_tq2_conc) = run_bench_matched(
        "hybrid_rrf_3way_tq2_rerank64",
        RetrievalBackend::HybridRrf3WayTq2Rerank64,
        ExecutionMode::Concurrent,
    )?;

    rep_tq4_seq.fidelity_top10 = Some(kammi_hybrid_runtime::eval_metrics::measure_fidelity(
        &pkts_tq4_seq,
        &pkts_ex_seq,
        "hybrid_rrf_3way_exact",
        10,
    ));
    rep_tq4_seq.fidelity_fusion_depth_24 = Some(
        kammi_hybrid_runtime::eval_metrics::measure_fidelity(
            &pkts_tq4_seq,
            &pkts_ex_seq,
            "hybrid_rrf_3way_exact",
            24,
        ),
    );
    rep_tq4_conc.fidelity_top10 = Some(kammi_hybrid_runtime::eval_metrics::measure_fidelity(
        &pkts_tq4_conc,
        &pkts_ex_conc,
        "hybrid_rrf_3way_exact",
        10,
    ));
    rep_tq4_conc.fidelity_fusion_depth_24 = Some(
        kammi_hybrid_runtime::eval_metrics::measure_fidelity(
            &pkts_tq4_conc,
            &pkts_ex_conc,
            "hybrid_rrf_3way_exact",
            24,
        ),
    );
    rep_tq2_conc.fidelity_top10 = Some(kammi_hybrid_runtime::eval_metrics::measure_fidelity(
        &pkts_tq2_conc,
        &pkts_ex_conc,
        "hybrid_rrf_3way_exact",
        10,
    ));
    rep_tq2_conc.fidelity_fusion_depth_24 = Some(
        kammi_hybrid_runtime::eval_metrics::measure_fidelity(
            &pkts_tq2_conc,
            &pkts_ex_conc,
            "hybrid_rrf_3way_exact",
            24,
        ),
    );

    // 6. Verify LazyHybridRuntime strict lazy-load, JSONL telemetry, shadow parity, and live revocation filtering
    let telemetry_test_path = b2_store_dir.join("telemetry_b2_smoke.jsonl");
    let _ = fs::remove_file(&telemetry_test_path);
    let svc = LazyHybridRuntime::new(
        true,
        b2_store_dir.clone(),
        sqlite_path.clone(),
        telemetry_test_path.clone(),
        model_root.clone(),
    );
    assert!(!svc.is_loaded(), "LazyHybridRuntime must not load before first query");
    let svc_r1 = svc.search(&HybridSearchRequest {
        query: "H1-QUAL-v03 candidate hierarchy TQ4-64".into(),
        limit: 5,
        backend: "hybrid_rrf_3way_tq4_rerank64".into(),
        packing_mode: "revised".into(),
        fallback_fts5: true,
        shadow_verify: true,
    });
    assert_eq!(svc_r1.status, "OK");
    assert!(svc_r1.lazy_loaded_on_this_call);
    assert!(svc.is_loaded());
    let svc_r2 = svc.search(&HybridSearchRequest {
        query: "FOB-01 Stage B1 incremental reuse key".into(),
        limit: 5,
        backend: "hybrid_rrf_3way_tq4_rerank64".into(),
        packing_mode: "ordinary".into(),
        fallback_fts5: true,
        shadow_verify: false,
    });
    assert!(!svc_r2.lazy_loaded_on_this_call);
    let telemetry_lines = fs::read_to_string(&telemetry_test_path)
        .unwrap_or_default()
        .lines()
        .count();

    // 7. Audit Revision-Group Discrepancy (H0-SCALE 469 docs / 23 groups vs B1/B2 402 docs / 12 v1 groups vs v2 stem fix)
    let mut h0s_multi: BTreeMap<String, Vec<String>> = BTreeMap::new();
    for d in &h0_scale.documents {
        if let Some(ref g) = d.revision_group_id {
            h0s_multi.entry(g.clone()).or_default().push(d.source_uri.clone());
        }
    }
    h0s_multi.retain(|_, v| v.len() >= 2);

    let b2_uris: std::collections::HashSet<String> = b2_cold_loaded
        .snapshot
        .documents
        .iter()
        .map(|d| d.source_uri.to_ascii_lowercase())
        .collect();
    let mut v1_groups: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut v2_groups: BTreeMap<String, Vec<String>> = BTreeMap::new();
    for d in &b2_cold_loaded.snapshot.documents {
        let camp = infer_campaign_for_uri(&d.source_uri);
        let (g1, _) = normalize_revision_stem(&camp, &d.source_uri);
        let (g2, _) = normalize_revision_stem_v2(&camp, &d.source_uri);
        v1_groups.entry(g1).or_default().push(d.source_uri.clone());
        v2_groups.entry(g2).or_default().push(d.source_uri.clone());
    }
    v1_groups.retain(|_, v| v.len() >= 2);
    v2_groups.retain(|_, v| v.len() >= 2);

    let mut group_audit_rows = Vec::new();
    let mut dotted_split_count = 0usize;
    let mut outside_root_count = 0usize;
    for (g, uris) in &h0s_multi {
        let missing_in_b2: Vec<&String> = uris
            .iter()
            .filter(|u| !b2_uris.contains(&u.to_ascii_lowercase()))
            .collect();
        let cause = if !missing_in_b2.is_empty() {
            outside_root_count += 1;
            "outside_sqlite_roots_docs_experiments_preservation"
        } else if v1_groups.contains_key(g) {
            "preserved_in_both_v1_and_v2"
        } else {
            dotted_split_count += 1;
            "dotted_version_suffix_split_by_v1_rfind"
        };
        group_audit_rows.push(json!({
            "h0_scale_group": g,
            "doc_count": uris.len(),
            "in_v1_snapshot_groups": v1_groups.contains_key(g),
            "recovered_by_v2_normalizer": v2_groups.contains_key(g),
            "cause": cause,
            "uris": uris,
        }));
    }

    let rev_audit = json!({
        "schema": "fob-01.b2.revision-group-audit/v1",
        "h0_scale_document_count": h0_scale.documents.len(),
        "h0_scale_multi_revision_groups": h0s_multi.len(),
        "live_sqlite_document_count": b2_cold_loaded.snapshot.documents.len(),
        "b1_b2_v1_multi_revision_groups": b2_cold_loaded.snapshot.revision_group_count,
        "b2_v2_normalizer_recovered_groups": v2_groups.len(),
        "root_cause_breakdown": {
            "preserved_in_both": h0s_multi.len().saturating_sub(dotted_split_count + outside_root_count),
            "dotted_version_suffix_bug_in_normalize_revision_stem_v1": dotted_split_count,
            "absent_outside_sqlite_library_roots": outside_root_count,
        },
        "priority_2_guidance": "Apply normalize_revision_stem_v2 before Priority 2 revision-aware scoring so the 9 dotted-version groups (-v1.1 / -v1.3 in bonsai-05-osg) are never orphaned as singletons.",
        "per_h0_scale_group": group_audit_rows,
    });
    fs::write(
        out_dir.join("FOB_01_B2_REVISION_GROUP_AUDIT.json"),
        serde_json::to_vec_pretty(&rev_audit)?,
    )?;

    let binary_manifest = json!({
        "schema": "fob-01.b2.binary-index-manifest/v1",
        "generation_id": b2_gen_id,
        "b1_reference_generation_id": b1_loaded.manifest.generation_id,
        "canonical_crates_modified": 0,
        "persistence_notes": {
            "corpus_snapshot": format!("{CORPUS_BIN_FILE}: bincode+BLAKE3+mmap direct snapshot load"),
            "wild02": format!("{WILD02_BIN_FILE}: bincode+BLAKE3+mmap direct TypedGraphIndex+DiscourseAnalysis+IDF+Passages zero-rebuild persistence"),
            "qps": format!("{QPS_FEED_BIN_FILE}: bincode+BLAKE3+mmap pre-normalized feed + exact QpsStats parity check (canonical phoenix-lexical-qps kept untouched, loaded concurrently with wild02 & phxe1)"),
        },
        "file_digests": {
            CORPUS_BIN_FILE: b2_manifest.file_hashes.get(CORPUS_BIN_FILE),
            QPS_FEED_BIN_FILE: b2_manifest.file_hashes.get(QPS_FEED_BIN_FILE),
            WILD02_BIN_FILE: b2_manifest.file_hashes.get(WILD02_BIN_FILE),
            "gemma300_q4.spans.phxe1": b2_manifest.file_hashes.get("gemma300_q4.spans.phxe1"),
            "gemma300_q4.b4.phxq1": b2_manifest.file_hashes.get("gemma300_q4.b4.phxq1"),
            "gemma300_q4.b2.phxq1": b2_manifest.file_hashes.get("gemma300_q4.b2.phxq1"),
        },
        "generation_load_comparison_ms": {
            "b1_legacy_open_ms": b1_loaded.open_timings.total_open_ms,
            "b1_wild02_rebuild_ms": b1_loaded.open_timings.wild02_load_ms,
            "b1_qps_rebuild_ms": b1_loaded.open_timings.qps_load_ms,
            "b2_binary_open_cold_timings": b2_cold_loaded.open_timings,
            "b2_binary_open_warm_dist_ms": b2_warm_open_dist,
            "speedup_cold_x": b1_loaded.open_timings.total_open_ms / b2_cold_loaded.open_timings.total_open_ms.max(0.001),
            "speedup_warm_p50_x": b1_loaded.open_timings.total_open_ms / b2_warm_open_dist.warm_p50_ms.max(0.001),
        },
        "parity_vs_b1_rebuild": {
            "queries_checked": queries.len(),
            "qps_top10_exact_matches": qps_bin_match,
            "qps_max_score_diff": qps_score_diff,
            "wild02_top10_exact_matches": w2_bin_match,
            "wild02_max_score_diff": w2_score_diff,
        },
        "sha256_manifest_file": sha256_hex(&fs::read(b2_cold_loaded.root_dir.join("manifest.json"))?),
    });
    fs::write(
        out_dir.join("FOB_01_B2_BINARY_INDEX_MANIFEST.json"),
        serde_json::to_vec_pretty(&binary_manifest)?,
    )?;

    let rss_bytes = current_rss_bytes();
    let gen_disk_bytes = dir_size_bytes(&b2_cold_loaded.root_dir);
    let b2_bench = json!({
        "schema": "fob-01.b2.lifecycle-and-benchmarks/v1",
        "diagnostic_scope_note": "Stage B2 operational engineering verification (matched warm-population timers + per-invocation containment). Zero confirmatory H1 evidence claimed.",
        "b2_store_dir": b2_store_dir.display().to_string(),
        "stale_staging_cleaned": cleaned_staging,
        "corpus_export_ms": corpus_export_ms,
        "generation_manifest": b2_manifest,
        "generation_disk_bytes": gen_disk_bytes,
        "generation_disk_mib": gen_disk_bytes as f64 / (1024.0 * 1024.0),
        "process_working_set_bytes": rss_bytes,
        "process_working_set_mib": rss_bytes as f64 / (1024.0 * 1024.0),
        "timer_reconciliation_note": "Resolved B1 sweep-0 vs sweeps-1..2 sampling mismatch: all component p50s now aggregate over the EXACT matched warm_packets slice as direct_e2e_wall_ms after per-invocation containment validation.",
        "lazy_service_smoke": {
            "first_call_lazy_loaded": svc_r1.lazy_loaded_on_this_call,
            "second_call_lazy_loaded": svc_r2.lazy_loaded_on_this_call,
            "first_call_shadow_overlap": svc_r1.shadow_top10_overlap_vs_exact,
            "telemetry_lines_written": telemetry_lines,
        },
        "methods": [
            rep_qps,
            rep_dense_ex,
            rep_w2,
            rep_ex_seq,
            rep_ex_conc,
            rep_tq4_seq,
            rep_tq4_conc,
            rep_tq2_conc,
        ],
    });
    fs::write(
        out_dir.join("FOB_01_B2_LIFECYCLE_AND_BENCHMARK_RESULTS.json"),
        serde_json::to_vec_pretty(&b2_bench)?,
    )?;

    println!("[B2] Suite complete. Reports emitted to {}", out_dir.display());
    Ok(())
}
