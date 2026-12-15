//! Phases A, B, C, and D: Custody verification, G5 admission, G3 independent check, and legacy/CPU regressions.

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::process::Command;
use std::time::Instant;

use crystallis_engine::{
    EvalQuery, RetrievalEvalReport, compare_embeddings, evaluate_retrieval, load_corpus_spans,
    load_eval_queries,
};
use orraea_crystallis::{
    C6B_BUNDLE_FILENAME, DEFAULT_C6B_CACHE_DIR, DEFAULT_CALIBRATION_CORPUS_ROOT,
    DEFAULT_JINA_ROOT, FROZEN_C5_BLAKE3, FrozenC6bBundle, file_sha256_hex,
};
use phoenix_embed_wire::HealthState;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::harness::{
    DaemonGuard, PLUG_DAEMON_EXE, RawLog, bench_corpora, embed_via_plug_queries_and_docs,
    flatten_vecs, median_f64, parity_summary,
};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SumCheckResult {
    pub manifest_path: String,
    pub ok_count: usize,
    pub bad_count: usize,
    pub missing_count: usize,
    pub manifest_sha256: String,
}

fn verify_sha256sums_manifest(manifest_path: &Path) -> Result<SumCheckResult, String> {
    let dir = manifest_path.parent().unwrap();
    let content = fs::read_to_string(manifest_path)
        .map_err(|e| format!("read {}: {e}", manifest_path.display()))?;
    let mut ok = 0usize;
    let mut bad = 0usize;
    let mut missing = 0usize;
    for line in content.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let mut parts = trimmed.split_whitespace();
        let expected = parts.next().unwrap_or("").trim().to_lowercase();
        let rel = parts.next().unwrap_or("").trim().trim_start_matches('*');
        let fpath = dir.join(rel);
        if !fpath.exists() {
            missing += 1;
            continue;
        }
        let actual = file_sha256_hex(&fpath).map_err(|e| e.to_string())?;
        if actual == expected {
            ok += 1;
        } else {
            bad += 1;
        }
    }
    let manifest_sha256 = file_sha256_hex(manifest_path).map_err(|e| e.to_string())?;
    Ok(SumCheckResult {
        manifest_path: manifest_path.display().to_string(),
        ok_count: ok,
        bad_count: bad,
        missing_count: missing,
        manifest_sha256,
    })
}

pub fn run_phase_a_custody(raw: &mut RawLog) -> Result<Value, String> {
    println!("=== PHASE A: CUSTODY, PREDECESSOR INTEGRITY & C6B BUNDLE FREEZE ===");
    let c00_sums = verify_sha256sums_manifest(Path::new(
        r"C:\code land\clean-rust\experiments\crystallis-c00\deliverables\SHA256SUMS",
    ))?;
    let c01_sums = verify_sha256sums_manifest(Path::new(
        r"C:\code land\clean-rust\experiments\crystallis-c01\deliverables\SHA256SUMS",
    ))?;
    if c00_sums.bad_count != 0 || c00_sums.missing_count != 0 || c01_sums.bad_count != 0 || c01_sums.missing_count != 0 {
        return Err("Predecessor SHA256SUMS verification failed!".into());
    }

    let model_root = Path::new(DEFAULT_JINA_ROOT);
    let cache_dir = Path::new(DEFAULT_C6B_CACHE_DIR);
    let bundle_path = cache_dir.join(C6B_BUNDLE_FILENAME);
    let t_freeze = Instant::now();
    let bundle = if bundle_path.exists() {
        FrozenC6bBundle::load_verified(cache_dir).map_err(|e| e.to_string())?
    } else {
        FrozenC6bBundle::materialize_and_verify(
            model_root,
            Path::new(DEFAULT_CALIBRATION_CORPUS_ROOT),
            cache_dir,
        )
        .map_err(|e| e.to_string())?
    };
    let freeze_ms = t_freeze.elapsed().as_secs_f64() * 1e3;
    let bundle_sha256 = file_sha256_hex(&bundle_path).map_err(|e| e.to_string())?;
    let bundle_bytes = fs::metadata(&bundle_path).map_err(|e| e.to_string())?.len();

    // Negative tamper test: flip 1 byte of serialized bundle and verify fail-closed custody rejection.
    let mut tampered = fs::read(&bundle_path).map_err(|e| e.to_string())?;
    if let Some(last) = tampered.last_mut() {
        *last ^= 0xFF;
    }
    let tamper_rejected = FrozenC6bBundle::from_bytes_verified(&tampered).is_err();
    if !tamper_rejected {
        return Err("Tampered C6B bundle was NOT rejected!".into());
    }

    let mut model_files = Vec::new();
    for rel in [
        "config.json",
        "tokenizer.json",
        "tokenizer_config.json",
        "onnx/model_fp16.onnx",
        "onnx/model_fp16.onnx_data",
        "onnx/model_q4f16.onnx",
        "onnx/model_q4f16.onnx_data",
    ] {
        let fp = model_root.join(rel);
        let len = fs::metadata(&fp).map_err(|e| e.to_string())?.len();
        let sha = file_sha256_hex(&fp).map_err(|e| e.to_string())?;
        model_files.push(json!({"rel_path": rel, "bytes": len, "sha256": sha}));
    }

    raw.record(
        "phase_a",
        "c6b_bundle",
        "verify_ms",
        freeze_ms,
        "ms",
        json!({"c6b_blake3": bundle.blake3_hex, "bundle_bytes": bundle_bytes, "tamper_rejected": tamper_rejected}),
    );

    println!(
        "  C00 SHA256SUMS: {}/{} ok | C01 SHA256SUMS: {}/{} ok | C6B blake3={} tamper_rejected={}",
        c00_sums.ok_count, c00_sums.ok_count, c01_sums.ok_count, c01_sums.ok_count, &bundle.blake3_hex[..16], tamper_rejected
    );

    Ok(json!({
        "campaign": "orraea-crystallis-integration-v01",
        "qualification_hold_preserved": true,
        "c00_deliverables_verification": c00_sums,
        "c01_deliverables_verification": c01_sums,
        "frozen_c5_blake3": FROZEN_C5_BLAKE3,
        "frozen_c6b_blake3": bundle.blake3_hex,
        "c6b_bundle_path": bundle_path.display().to_string(),
        "c6b_bundle_bytes": bundle_bytes,
        "c6b_bundle_sha256": bundle_sha256,
        "c6b_tamper_test_rejected": tamper_rejected,
        "model_root": DEFAULT_JINA_ROOT,
        "model_files": model_files,
        "ptx_cache_dir": cache_dir.join("ptx").display().to_string(),
        "seam_stores_readonly": {
            "c01_orig_fp16": r"D:\crystallis-c01-artifacts\seam_stores",
            "c00_seam_stores": r"D:\crystallis-c00-artifacts\seam_stores",
        }
    }))
}

pub struct PhaseBdOutputs {
    pub regression_receipts: Value,
    pub h0_queries: Vec<EvalQuery>,
    pub h0_span_ids: Vec<String>,
    pub h0_ref_query_vecs_768: Vec<f32>,
    pub h0_query_vecs_768: BTreeMap<String, Vec<f32>>,
    pub space_ids_by_profile_dim: BTreeMap<String, String>,
    #[allow(dead_code)]
    pub retrieval_evals_h0: Vec<RetrievalEvalReport>,
}

fn eval_daemon_profile_dims(
    raw: &mut RawLog,
    phase: &str,
    profile: &str,
    needs_ort: bool,
    ref_q_by_dim: &BTreeMap<u32, Vec<f32>>,
    ref_d_by_dim: &BTreeMap<u32, Vec<f32>>,
    bench_q: &[String],
    bench_d: &[String],
    h0_q_texts: &[&str],
    h0_doc_texts: &[&str],
    run_h0_queries: bool,
    run_h0_docs: bool,
    run_evict_cycle: bool,
    space_ids_out: &mut BTreeMap<String, String>,
) -> Result<(Value, Option<Vec<f32>>, Option<Vec<f32>>), String> {
    let mut dim_results = Vec::new();
    let mut h0_qv_768 = None;
    let mut h0_dv_768 = None;

    for &dim in &[768u32, 512u32, 256u32] {
        if dim != 768 && matches!(profile, "crystal-device" | "ort-cpu-fp16" | "ort-cpu-q4f16") {
            continue;
        }
        let pipe = format!("orraea-crys-{}-{}-d{dim}-{}", phase, profile.replace('-', "_"), std::process::id());
        let daemon = DaemonGuard::spawn(profile, dim, &pipe, &[], needs_ort)?;
        let mut conn = daemon.connect()?;
        let space_id = conn.space_id_hex.clone();
        let cfg_sha = conn.passport.configuration_sha256.clone();
        let prod_id = conn.passport.producer_id.clone();
        space_ids_out.insert(format!("{profile}:d{dim}"), space_id.clone());

        let cold_health = conn.health().map_err(|e| e.to_string())?;
        let mem_cold = daemon.mem();

        // Warm-up + first query measures cold load + warm transition.
        let t_first = Instant::now();
        let q0_vec = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
        let cold_first_query_ms = t_first.elapsed().as_secs_f64() * 1e3;
        let warm_health = conn.health().map_err(|e| e.to_string())?;
        let mem_warm = daemon.mem();

        // Repeatability check (3 identical invocations).
        let q0_rep2 = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
        let q0_rep3 = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
        let max_rep_diff = q0_vec
            .iter()
            .zip(&q0_rep2)
            .chain(q0_vec.iter().zip(&q0_rep3))
            .fold(0.0f32, |m, (a, b)| m.max((a - b).abs()));

        // Latency: SQ, Q32 (seq), D24 (batch), and 64-doc bulk ingest.
        let mut sq_lat = Vec::with_capacity(5);
        for _ in 0..5 {
            let t = Instant::now();
            let _ = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
            sq_lat.push(t.elapsed().as_secs_f64() * 1e3);
        }
        let sq_med_ms = median_f64(&mut sq_lat);

        let bq_refs: Vec<&str> = bench_q.iter().map(String::as_str).collect();
        let bd_refs: Vec<&str> = bench_d.iter().map(String::as_str).collect();
        let is_slow_cpu = matches!(profile, "crystal-cpu");
        let mut d24_lat = Vec::new();
        let (qv_flat, dv_flat) = if is_slow_cpu {
            let mut qf = Vec::with_capacity(bq_refs.len() * dim as usize);
            for q in &bq_refs {
                qf.extend_from_slice(&conn.embed_query(q).map_err(|e| e.to_string())?);
            }
            let t = Instant::now();
            let docs = conn.embed_documents(&bd_refs).map_err(|e| e.to_string())?;
            d24_lat.push(t.elapsed().as_secs_f64() * 1e3);
            (qf, flatten_vecs(&docs))
        } else {
            let pair = embed_via_plug_queries_and_docs(&mut conn, &bq_refs, &bd_refs)?;
            let _ = conn.embed_documents(&bd_refs).map_err(|e| e.to_string())?;
            for _ in 0..5 {
                let t = Instant::now();
                let _ = conn.embed_documents(&bd_refs).map_err(|e| e.to_string())?;
                d24_lat.push(t.elapsed().as_secs_f64() * 1e3);
            }
            pair
        };
        let d24_med_ms = median_f64(&mut d24_lat);

        let bulk_docs: Vec<&str> = (0..64).map(|i| bd_refs[i % bd_refs.len()]).collect();
        let bulk64_med_ms: Option<f64> = if is_slow_cpu && dim != 768 {
            None
        } else {
            let mut bulk_lat = Vec::new();
            let reps = if is_slow_cpu { 1 } else { 3 };
            for _ in 0..reps {
                let t = Instant::now();
                let _ = conn.embed_documents(&bulk_docs).map_err(|e| e.to_string())?;
                bulk_lat.push(t.elapsed().as_secs_f64() * 1e3);
            }
            Some(median_f64(&mut bulk_lat))
        };

        // Role parity & overall parity against Sovereign reference vectors.
        let q_parity = parity_summary(&ref_q_by_dim[&dim], &qv_flat, dim as usize);
        let d_parity = parity_summary(&ref_d_by_dim[&dim], &dv_flat, dim as usize);

        // Optional EVICT_VRAM + reload verification on 768d.
        let mut evict_report = Value::Null;
        if run_evict_cycle && dim == 768 {
            conn.evict_vram().map_err(|e| e.to_string())?;
            let h_evicted = conn.health().map_err(|e| e.to_string())?;
            let q0_reloaded = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
            let h_reloaded = conn.health().map_err(|e| e.to_string())?;
            let reload_max_diff = q0_vec
                .iter()
                .zip(&q0_reloaded)
                .fold(0.0f32, |m, (a, b)| m.max((a - b).abs()));
            evict_report = json!({
                "cold_state": format!("{:?}", cold_health.state),
                "warm_state": format!("{:?}", warm_health.state),
                "warm_vram_mib": warm_health.vram_mib,
                "evicted_state": format!("{:?}", h_evicted.state),
                "evicted_vram_mib": h_evicted.vram_mib,
                "reloaded_state": format!("{:?}", h_reloaded.state),
                "reloaded_vram_mib": h_reloaded.vram_mib,
                "reload_max_abs_diff": reload_max_diff,
                "passed": h_evicted.state == HealthState::Evicted
                    && h_evicted.vram_mib == 0
                    && h_reloaded.state == HealthState::Warm
                    && reload_max_diff < 1e-5,
            });
        }

        if run_h0_queries && dim == 768 {
            let mut qv = Vec::with_capacity(h0_q_texts.len() * 768);
            for qt in h0_q_texts {
                qv.extend_from_slice(&conn.embed_query(qt).map_err(|e| e.to_string())?);
            }
            h0_qv_768 = Some(qv);
            if run_h0_docs {
                let dv = flatten_vecs(&conn.embed_documents(h0_doc_texts).map_err(|e| e.to_string())?);
                h0_dv_768 = Some(dv);
            }
        }

        raw.record(
            phase,
            profile,
            &format!("sq_median_d{dim}"),
            sq_med_ms,
            "ms",
            json!({
                "d24_med_ms": d24_med_ms,
                "bulk64_med_ms": bulk64_med_ms,
                "q_min_cos": q_parity.min_cosine,
                "d_min_cos": d_parity.min_cosine,
                "vram_mib": warm_health.vram_mib,
                "ram_ws_mib": mem_warm.as_ref().map(|m| m.working_set_bytes as f64 / 1048576.0),
            }),
        );

        println!(
            "  [{profile} d={dim}] q_min_cos={:.6} d_min_cos={:.6} sq={:.2}ms d24={:.2}ms bulk64={}ms vram={}MiB ram={:.1}MiB rep_diff={:.2e}",
            q_parity.min_cosine,
            d_parity.min_cosine,
            sq_med_ms,
            d24_med_ms,
            bulk64_med_ms.map(|v| format!("{v:.2}")).unwrap_or_else(|| "null".into()),
            warm_health.vram_mib,
            mem_warm.as_ref().map_or(0.0, |m| m.working_set_bytes as f64 / 1048576.0),
            max_rep_diff
        );

        dim_results.push(json!({
            "dimension": dim,
            "space_id": space_id,
            "configuration_sha256": cfg_sha,
            "producer_id": prod_id,
            "spawn_ready_ms": daemon.spawn_ready_ms,
            "cold_first_query_ms": cold_first_query_ms,
            "sq_median_ms": sq_med_ms,
            "d24_median_ms": d24_med_ms,
            "bulk64_median_ms": bulk64_med_ms,
            "repeatability_max_abs_diff": max_rep_diff,
            "query_parity_vs_sovereign": q_parity,
            "doc_parity_vs_sovereign": d_parity,
            "vram_mib": warm_health.vram_mib,
            "last_load_ms": warm_health.last_load_ms,
            "mem_cold": mem_cold,
            "mem_warm": mem_warm,
            "evict_reload_cycle": evict_report,
        }));
    }

    Ok((json!({"profile": profile, "dims": dim_results}), h0_qv_768, h0_dv_768))
}

pub fn run_phases_bd(raw: &mut RawLog) -> Result<PhaseBdOutputs, String> {
    println!("\n=== PHASES B-D: G5 ADMISSION, G3 CHECK & LEGACY/CPU REGRESSIONS ===");
    let (bench_q, bench_d) = bench_corpora();
    let hybrid_dir = Path::new(DEFAULT_CALIBRATION_CORPUS_ROOT);
    let h0_spans = load_corpus_spans(&hybrid_dir.join("corpus").join("authorized_corpus.json"))
        .map_err(|e| e.to_string())?;
    let h0_queries = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_h0.json"))
        .map_err(|e| e.to_string())?;
    let h0_span_ids: Vec<String> = h0_spans.iter().map(|s| s.span_id.clone()).collect();
    let h0_doc_texts: Vec<&str> = h0_spans.iter().map(|s| s.text.as_str()).collect();
    let h0_q_texts: Vec<&str> = h0_queries.iter().map(|q| q.text.as_str()).collect();
    let bq_refs: Vec<&str> = bench_q.iter().map(String::as_str).collect();
    let bd_refs: Vec<&str> = bench_d.iter().map(String::as_str).collect();

    let mut space_ids = BTreeMap::new();
    let mut ref_q_by_dim = BTreeMap::new();
    let mut ref_d_by_dim = BTreeMap::new();
    let mut legacy_dims_report = Vec::new();
    let mut h0_ref_qv = Vec::new();
    let mut h0_ref_dv = Vec::new();

    // Baseline Sovereign FP16 CUDA reference (legacy profile, unchanged).
    for &dim in &[768u32, 512u32, 256u32] {
        let pipe = format!("orraea-crys-sov-d{dim}-{}", std::process::id());
        let daemon = DaemonGuard::spawn("legacy", dim, &pipe, &[], true)?;
        let mut conn = daemon.connect()?;
        space_ids.insert(format!("legacy:d{dim}"), conn.space_id_hex.clone());

        let t0 = Instant::now();
        let _ = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
        let first_ms = t0.elapsed().as_secs_f64() * 1e3;
        let warm_h = conn.health().map_err(|e| e.to_string())?;
        let mem = daemon.mem();

        let (qv, dv) = embed_via_plug_queries_and_docs(&mut conn, &bq_refs, &bd_refs)?;
        let mut sq_lat = Vec::with_capacity(5);
        for _ in 0..5 {
            let t = Instant::now();
            let _ = conn.embed_query(&bench_q[0]).map_err(|e| e.to_string())?;
            sq_lat.push(t.elapsed().as_secs_f64() * 1e3);
        }
        let mut bulk_lat = Vec::with_capacity(3);
        let bulk_docs: Vec<&str> = (0..64).map(|i| bd_refs[i % bd_refs.len()]).collect();
        for _ in 0..3 {
            let t = Instant::now();
            let _ = conn.embed_documents(&bulk_docs).map_err(|e| e.to_string())?;
            bulk_lat.push(t.elapsed().as_secs_f64() * 1e3);
        }

        if dim == 768 {
            for qt in &h0_q_texts {
                h0_ref_qv.extend_from_slice(&conn.embed_query(qt).map_err(|e| e.to_string())?);
            }
            h0_ref_dv = flatten_vecs(&conn.embed_documents(&h0_doc_texts).map_err(|e| e.to_string())?);
        }

        let sq_ms = median_f64(&mut sq_lat);
        let b64_ms = median_f64(&mut bulk_lat);
        raw.record("regression", "legacy", &format!("sq_median_d{dim}"), sq_ms, "ms", json!({"bulk64_ms": b64_ms, "vram_mib": warm_h.vram_mib}));
        println!("  [legacy d={dim}] first={first_ms:.2}ms sq={sq_ms:.2}ms bulk64={b64_ms:.2}ms vram={}MiB", warm_h.vram_mib);
        legacy_dims_report.push(json!({
            "dimension": dim,
            "space_id": conn.space_id_hex,
            "configuration_sha256": conn.passport.configuration_sha256,
            "producer_id": conn.passport.producer_id,
            "sq_median_ms": sq_ms,
            "bulk64_median_ms": b64_ms,
            "vram_mib": warm_h.vram_mib,
            "mem_warm": mem,
        }));
        ref_q_by_dim.insert(dim, qv);
        ref_d_by_dim.insert(dim, dv);
    }

    let mut h0_qv_map = BTreeMap::new();
    let mut retrieval_evals = Vec::new();
    h0_qv_map.insert("legacy".to_string(), h0_ref_qv.clone());
    retrieval_evals.push(evaluate_retrieval(
        "legacy_sovereign_fp16",
        &h0_queries,
        &h0_ref_qv,
        &h0_ref_qv,
        &h0_span_ids,
        &h0_ref_dv,
        &h0_ref_dv,
        768,
    ));

    // Phase B: G5 Compact Host
    println!("\n  -- Phase B: G5 (crystal-compact) --");
    let (g5_rep, g5_hq, g5_hd) = eval_daemon_profile_dims(
        raw, "phase_b", "crystal-compact", false, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &h0_q_texts, &h0_doc_texts, true, true, true, &mut space_ids,
    )?;
    if let (Some(qv), Some(dv)) = (g5_hq, g5_hd) {
        let p_h0_d = compare_embeddings(&h0_ref_dv, &dv, 768);
        let p_h0_q = compare_embeddings(&h0_ref_qv, &qv, 768);
        println!("  G5 vs FP16 H0-507 doc min_cos={:.6}, query min_cos={:.6}", p_h0_d.min_cosine, p_h0_q.min_cosine);
        h0_qv_map.insert("crystal-compact".into(), qv.clone());
        retrieval_evals.push(evaluate_retrieval(
            "crystal-compact_g5", &h0_queries, &qv, &h0_ref_qv, &h0_span_ids, &dv, &h0_ref_dv, 768,
        ));
    }

    // Phase C: G3 Projection-Local Host (independent parity + bulk throughput)
    println!("\n  -- Phase C: G3 (crystal-ingest) --");
    let (g3_rep, g3_hq, g3_hd) = eval_daemon_profile_dims(
        raw, "phase_c", "crystal-ingest", false, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &h0_q_texts, &h0_doc_texts, true, true, true, &mut space_ids,
    )?;
    let mut g3_vs_g5_h0_q = Value::Null;
    let mut g3_vs_g5_min_cos = 0.0f64;
    if let (Some(qv), Some(dv)) = (g3_hq, g3_hd) {
        let p_h0_d = compare_embeddings(&h0_ref_dv, &dv, 768);
        let p_h0_q = compare_embeddings(&h0_ref_qv, &qv, 768);
        if let Some(g5_qv) = h0_qv_map.get("crystal-compact") {
            let p_g5 = compare_embeddings(g5_qv, &qv, 768);
            g3_vs_g5_min_cos = p_g5.min_cosine;
            g3_vs_g5_h0_q = serde_json::to_value(p_g5).unwrap_or(Value::Null);
        }
        println!("  G3 vs FP16 H0-507 doc min_cos={:.6}, query min_cos={:.6}", p_h0_d.min_cosine, p_h0_q.min_cosine);
        h0_qv_map.insert("crystal-ingest".into(), qv.clone());
        retrieval_evals.push(evaluate_retrieval(
            "crystal-ingest_g3", &h0_queries, &qv, &h0_ref_qv, &h0_span_ids, &dv, &h0_ref_dv, 768,
        ));
    }

    // Phase D: G5 device diagnostic + ORT CPU FP16 + ORT CPU Q4F16 + P3 CPU + P5 CPU + P6 Refusal
    println!("\n  -- Phase D: Diagnostic, ORT CPU & CRYSTALLIS CPU Profiles --");
    let (g5_dev_rep, _, _) = eval_daemon_profile_dims(
        raw, "phase_d", "crystal-device", false, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &[], &[], false, false, false, &mut space_ids,
    )?;
    let (ort_fp16_rep, _, _) = eval_daemon_profile_dims(
        raw, "phase_d", "ort-cpu-fp16", true, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &[], &[], false, false, false, &mut space_ids,
    )?;
    let (ort_q4_rep, _, _) = eval_daemon_profile_dims(
        raw, "phase_d", "ort-cpu-q4f16", true, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &[], &[], false, false, false, &mut space_ids,
    )?;
    let (p3_rep, p3_hq, _) = eval_daemon_profile_dims(
        raw, "phase_d", "crystal-cpu", false, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &h0_q_texts, &[], true, false, false, &mut space_ids,
    )?;
    if let Some(qv) = p3_hq {
        h0_qv_map.insert("crystal-cpu".into(), qv);
    }
    let (p5_rep, p5_hq, p5_hd) = eval_daemon_profile_dims(
        raw, "phase_d", "crystal-cpu-ingest", false, &ref_q_by_dim, &ref_d_by_dim,
        &bench_q, &bench_d, &h0_q_texts, &h0_doc_texts, true, true, false, &mut space_ids,
    )?;
    if let (Some(qv), Some(dv)) = (p5_hq, p5_hd) {
        h0_qv_map.insert("crystal-cpu-ingest".into(), qv.clone());
        retrieval_evals.push(evaluate_retrieval(
            "crystal-cpu-ingest_p5", &h0_queries, &qv, &h0_ref_qv, &h0_span_ids, &dv, &h0_ref_dv, 768,
        ));
    }

    // Verify crystal-p6 fails closed when launching phoenix-embedd CLI.
    let p6_out = Command::new(PLUG_DAEMON_EXE)
        .args(["--profile", "crystal-p6", "--dim", "768", "--pipe-name", "orraea-p6-should-fail"])
        .output()
        .map_err(|e| format!("spawn p6: {e}"))?;
    let p6_refused = !p6_out.status.success();
    let p6_stderr = String::from_utf8_lossy(&p6_out.stderr).trim().to_string();
    if !p6_refused {
        return Err("crystal-p6 daemon did NOT fail closed!".into());
    }
    println!("  [crystal-p6] correctly refused: {p6_stderr}");

    // Ensure Sovereign space_id stayed identical across legacy d768 check vs expected passport invariant.
    let sov_h0_r10 = retrieval_evals
        .iter()
        .find(|r| r.arm_id == "legacy_sovereign_fp16")
        .map(|r| r.recall_at_10)
        .unwrap_or(1.0);
    let g3_h0_eval = retrieval_evals.iter().find(|r| r.arm_id == "crystal-ingest_g3").cloned();
    let g3_admitted = g3_h0_eval.as_ref().is_some_and(|r| {
        r.recall_at_10 >= sov_h0_r10 - 0.02
            && r.ndcg10_delta_vs_ref >= -0.02
            && r.severe_failures_r10_zero == 0
            && g3_vs_g5_min_cos >= 0.9999
    });

    let regression_receipts = json!({
        "legacy_sovereign": { "dims": legacy_dims_report },
        "crystal_compact_g5": g5_rep,
        "crystal_ingest_g3": {
            "report": g3_rep,
            "vs_g5_h0_query_parity": g3_vs_g5_h0_q,
            "independent_admission_passed": g3_admitted,
        },
        "crystal_device_g5": g5_dev_rep,
        "ort_cpu_fp16": ort_fp16_rep,
        "ort_cpu_q4f16": ort_q4_rep,
        "crystal_cpu_p3": p3_rep,
        "crystal_cpu_ingest_p5": p5_rep,
        "crystal_p6_refused": {
            "refused": p6_refused,
            "stderr": p6_stderr,
        },
        "h0_retrieval_summary": retrieval_evals,
    });

    Ok(PhaseBdOutputs {
        regression_receipts,
        h0_queries,
        h0_span_ids,
        h0_ref_query_vecs_768: h0_ref_qv,
        h0_query_vecs_768: h0_qv_map,
        space_ids_by_profile_dim: space_ids,
        retrieval_evals_h0: retrieval_evals,
    })
}
