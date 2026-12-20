//! CRYSTALLIS C01 · Integrated Camps 01–06 Runner (`c01-full`).
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};
use std::thread;
use std::time::Instant;

use crystallis_core::{
    current_process_memory, F32LayerWeights, JinaFp16Checkpoint, ProjKind, DEFAULT_JINA_ROOT,
    HIDDEN_SIZE, INTERMEDIATE_SIZE, NUM_LAYERS,
};
use crystallis_cpu::c01_kernels::{
    audit_integer_safety, build_c01_cpu_layers, C01CpuFlavor, C01PackedLayer,
};
use crystallis_cpu::{
    CalibrationStats, CpuHostModel, CpuScratch, CpuTrunk,
};
use crystallis_cuda::tensor_crystal::{GpuArithMode, TensorCrystalEngine};
use crystallis_cuda::GpuEmbedPlacement;
use crystallis_engine::{
    compare_embeddings, eval_orraea_seam_arm, evaluate_retrieval, load_corpus_spans,
    load_eval_queries, load_jina_tokenizer, slice_and_l2_normalize_mrl, tokenize_with_prefix,
    write_isolated_phxe1_and_tq,
};
use crystallis_quant::{
    quantize_linear_matrix, QuantConfig, QuantizedLinear, ScalarCodebook, ScaleOptMode,
    SignedBlockHadamard, DEFAULT_ROTATION_SEED,
};
use phoenix_embed::{
    EmbeddingBatchOrder, OrtExecutionProviderPreference, OrtTextEmbedConfig, OrtTextEmbedder,
    TextEmbeddingInputPrefix, TextEmbeddingPooling, TextEmbeddingProfile,
};
use serde_json::json;

use crate::exp_ab::calibration_texts;

type Res<T> = Result<T, Box<dyn std::error::Error>>;
type QLayer7 = (
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
    QuantizedLinear,
);

fn jina_bench_corpora() -> (Vec<String>, Vec<String>) {
    let q_templates = [
        "Query: how does the refuge tear open and threaten the characters?",
        "Query: which retention window governs lot intake after supersession verification?",
        "Query: what caused Kai and Aella to brace as the hidden structure began failing?",
        "Query: how are Matryoshka representations truncated and normalized cleanly?",
    ];
    let queries: Vec<String> = (0..32).map(|i| q_templates[i % q_templates.len()].to_owned()).collect();
    let short = "Document: The refuge tore open while the room lost its certainty.";
    let medium = "Document: Kai and Aella braced as the hidden structure began to fail. Evidence from the archive shows repeated structural stress across three conservation boundaries and delayed audit verification across linked revisions.";
    let irrelevant = "Document: A recipe note describes lemon bread, citrus zest, butter, flour, and quiet kitchen work on a Sunday afternoon.";
    let long_clause = " Verification protocols require that every durable source binding preserves exact UTF-8 byte intervals, SHA-256 content digests, and canonical identity resolution under bounded hop traversal without silent fallback.";
    let docs: Vec<String> = (0..24)
        .map(|i| match i % 4 {
            0 => short.to_owned(),
            1 => format!("{medium}{}", long_clause.repeat(3)),
            2 => irrelevant.to_owned(),
            _ => format!("{medium}{}", long_clause.repeat(6)),
        })
        .collect();
    (queries, docs)
}

fn median(vals: &mut [f64]) -> f64 {
    vals.sort_by(|a, b| a.total_cmp(b));
    vals[vals.len() / 2]
}

fn pct(vals: &mut [f64], p: f64) -> f64 {
    vals.sort_by(|a, b| a.total_cmp(b));
    vals[((vals.len() - 1) as f64 * p).round() as usize]
}

fn pack_ql_layers(
    fp16_layers: &[F32LayerWeights],
    rot_768: &SignedBlockHadamard,
    rot_3072: &SignedBlockHadamard,
    bus_cov_rot: &[Vec<(Vec<f64>, Vec<Vec<f64>>)>],
    scale_mode: ScaleOptMode,
) -> Vec<QLayer7> {
    let cb = ScalarCodebook::gaussian_lloyd_max(4);
    let mut out = Vec::with_capacity(NUM_LAYERS);
    for l in 0..NUM_LAYERS {
        let build = |kind: ProjKind| -> QuantizedLinear {
            let w = fp16_layers[l].proj(kind);
            let rot = if w.in_dim == 768 { rot_768 } else { rot_3072 };
            let bus_idx = match kind {
                ProjKind::Q | ProjKind::K | ProjKind::V => 0,
                ProjKind::O => 1,
                ProjKind::Gate | ProjKind::Up => 2,
                ProjKind::Down => 3,
            };
            let (_, ref b_rot) = bus_cov_rot[l][bus_idx];
            let cfg = QuantConfig {
                bits: 4,
                group_size: 256,
                rotate: true,
                codebook_kind: cb.kind,
                scale_mode,
                opt_iters: 8,
                qjl_residual: false,
                round_scale_to_f16: true,
                seed: DEFAULT_ROTATION_SEED,
            };
            quantize_linear_matrix(
                w,
                &cfg,
                Some(rot),
                cb.clone(),
                None,
                if matches!(scale_mode, ScaleOptMode::ActivationBlockCov) {
                    Some(b_rot.as_slice())
                } else {
                    None
                },
            )
        };
        out.push((
            build(ProjKind::Q),
            build(ProjKind::K),
            build(ProjKind::V),
            build(ProjKind::O),
            build(ProjKind::Gate),
            build(ProjKind::Up),
            build(ProjKind::Down),
        ));
    }
    out
}

fn hash_ql_identity(qls: &[QLayer7]) -> String {
    let mut h = blake3::Hasher::new();
    for (q, k, v, o, g, u, d) in qls {
        for m in [q, k, v, o, g, u, d] {
            h.update(&m.packed_codes);
            h.update(bytemuck::cast_slice(&m.scales_f16));
        }
    }
    h.finalize().to_hex().to_string()
}

fn log_raw(f: &mut fs::File, exp: &str, arm: &str, metric: &str, val: f64, unit: &str, details: serde_json::Value) {
    let _ = writeln!(
        f,
        "{}",
        serde_json::to_string(&json!({
            "experiment": exp, "arm": arm, "metric": metric, "value": val, "unit": unit, "details": details
        }))
        .unwrap_or_default()
    );
}

pub fn run(deliv: &Path, art_dir: &Path) -> Res<()> {
    fs::create_dir_all(deliv)?;
    fs::create_dir_all(art_dir)?;
    let mut raw_f = OpenOptions::new()
        .create(true)
        .append(true)
        .open(deliv.join("RAW-MEASUREMENTS.jsonl"))?;

    let model_root = Path::new(DEFAULT_JINA_ROOT);
    let hybrid_dir = Path::new(r"C:\code land\clean-rust\experiments\phoenix-hybrid-01");
    let ckpt = JinaFp16Checkpoint::open(model_root)?;
    let (_, _, _, fp16_layers) = ckpt.load_all_layers_f32()?;
    let rot_768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
    let rot_3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);
    let tok = load_jina_tokenizer(model_root, 1024)?;

    let host_rot = CpuHostModel::from_checkpoint(&ckpt, Some(rot_768.clone()), Some(rot_3072.clone()))?;

    // Calibration block cov for C6B (disjoint calibration_texts)
    let cal_texts = calibration_texts(hybrid_dir)?;
    let cal_ids = tokenize_with_prefix(&tok, "", &cal_texts)?;
    let mut cal_stats = CalibrationStats::new();
    let mut sc = CpuScratch::default();
    for ch in cal_ids.chunks(8) {
        let sl: Vec<&[u32]> = ch.iter().map(Vec::as_slice).collect();
        let _ = host_rot.forward_varlen(
            CpuTrunk::ExactOrReconstructed(&fp16_layers),
            &sl,
            HIDDEN_SIZE,
            8,
            &mut sc,
            Some(&mut cal_stats),
            None,
        );
    }
    let mut bus_cov_rot = Vec::with_capacity(NUM_LAYERS);
    for l in 0..NUM_LAYERS {
        let mut row = Vec::with_capacity(4);
        for b in 0..4 {
            let (_d, blks) = cal_stats.layers[l][b].finalized_diag_and_blocks();
            let rr = if b == 3 { &rot_3072 } else { &rot_768 };
            let rblks: Vec<Vec<f64>> = blks
                .iter()
                .enumerate()
                .map(|(bi, blk)| rr.rotate_covariance_block_f64(bi, blk))
                .collect();
            let mut rdiag = Vec::with_capacity(rr.dim);
            for rb in &rblks {
                for i in 0..256 {
                    rdiag.push(rb[i * 256 + i]);
                }
            }
            row.push((rdiag, rblks));
        }
        bus_cov_rot.push(row);
    }

    println!("=== FREEZING C5 AND C6B CANDIDATES ===");
    let ql_c5 = pack_ql_layers(&fp16_layers, &rot_768, &rot_3072, &bus_cov_rot, ScaleOptMode::AlternatingMse);
    let ql_c6b = pack_ql_layers(&fp16_layers, &rot_768, &rot_3072, &bus_cov_rot, ScaleOptMode::ActivationBlockCov);
    let c5_hash = hash_ql_identity(&ql_c5);
    let c6b_hash = hash_ql_identity(&ql_c6b);
    println!("  C5  blake3={}", &c5_hash[..24]);
    println!("  C6B blake3={}", &c6b_hash[..24]);

    // Benchmark corpora
    let (bench_queries, bench_docs) = jina_bench_corpora();
    let bq_ids = tokenize_with_prefix(&tok, "", &bench_queries)?;
    let bd_ids = tokenize_with_prefix(&tok, "", &bench_docs)?;
    let sq_toks: usize = bq_ids[0].len();
    let q32_toks: usize = bq_ids.iter().map(Vec::len).sum();
    let d24_toks: usize = bd_ids.iter().map(Vec::len).sum();
    println!("  Verified token counts: SQ={} Q32={} DOCS_24={}", sq_toks, q32_toks, d24_toks);

    // G0: Sovereign CUDA FP16 baseline
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    unsafe { std::env::set_var("PHOENIX_EMBED_CUDA_GRAPH", "1") };
    let t_sov_load = Instant::now();
    let sov = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(),
        batch_size: 32,
        max_length: 1024,
        profile: TextEmbeddingProfile::Native768,
        prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::TokenBudgeted,
        execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let sov_load_ms = t_sov_load.elapsed().as_secs_f64() * 1e3;
    let sq_txt = [&bench_queries[0][..]];
    let _ = sov.embed_texts(&sq_txt)?;
    let oracle_q32: Vec<f32> = sov.embed_texts(&bench_queries)?.into_iter().flatten().collect();
    let _ = sov.embed_texts(&bench_docs)?;
    let mut sq_g0 = Vec::with_capacity(7);
    for _ in 0..7 { let t = Instant::now(); let _ = sov.embed_texts(&sq_txt)?; sq_g0.push(t.elapsed().as_secs_f64() * 1e3); }
    let mut q32_g0 = Vec::with_capacity(7);
    for _ in 0..7 { let t = Instant::now(); let _ = sov.embed_texts(&bench_queries)?; q32_g0.push(t.elapsed().as_secs_f64() * 1e3); }
    let mut d24_g0 = Vec::with_capacity(5);
    for _ in 0..5 { let t = Instant::now(); let _ = sov.embed_texts(&bench_docs)?; d24_g0.push(t.elapsed().as_secs_f64() * 1e3); }
    drop(sov);
    let g0_sq = median(&mut sq_g0);
    let g0_q32 = median(&mut q32_g0);
    let g0_d24 = median(&mut d24_g0);
    println!("  G0 Sovereign FP16: load={:.1}ms SQ={:.3}ms Q32={:.3}ms D24={:.3}ms", sov_load_ms, g0_sq, g0_q32, g0_d24);

    // === CAMP 01 & 02: GPU DIAGNOSTIC LADDER (G1, G2, G2Baked, G3, G5 on C6B) ===
    println!("\n=== CAMP 01 & 02: END-TO-END GPU ATTRIBUTION & TENSOR CRYSTAL ===");
    let ptx_dir = art_dir.join("ptx");
    let sq_sl = [&bq_ids[0][..]];
    let q32_sl: Vec<&[u32]> = bq_ids.iter().map(Vec::as_slice).collect();
    let d24_sl: Vec<&[u32]> = bd_ids.iter().map(Vec::as_slice).collect();

    let mut gpu_arms_json = Vec::new();
    let mut g5_host_q32_vecs = Vec::new();
    let mut g1_host_q32_vecs = Vec::new();

    for &(mode, place, tag) in &[
        (GpuArithMode::G1Simt, GpuEmbedPlacement::HostPinnedAsyncF16, "G1_simt_host"),
        (GpuArithMode::G2ReconCublas, GpuEmbedPlacement::HostPinnedAsyncF16, "G2_recon_fp16_cublas_host"),
        (GpuArithMode::G2BakedCublas, GpuEmbedPlacement::HostPinnedAsyncF16, "G2b_baked_fp16_cublas_host"),
        (GpuArithMode::G3ProjLocal, GpuEmbedPlacement::HostPinnedAsyncF16, "G3_projlocal_decode_host"),
        (GpuArithMode::G5TensorCrystal, GpuEmbedPlacement::HostPinnedAsyncF16, "G5_tensor_crystal_host"),
        (GpuArithMode::G5TensorCrystal, GpuEmbedPlacement::DeviceResidentF16, "G5_tensor_crystal_dev"),
    ] {
        let mut eng = TensorCrystalEngine::load(&ckpt, &ql_c6b, &fp16_layers, &rot_768, &rot_3072, mode, place, &ptx_dir)?;
        let _ = eng.run_varlen(&sq_sl, HIDDEN_SIZE, true)?;
        let out_q32 = eng.run_varlen(&q32_sl, HIDDEN_SIZE, true)?;
        let _ = eng.run_varlen(&d24_sl, HIDDEN_SIZE, true)?;
        if tag == "G5_tensor_crystal_host" { g5_host_q32_vecs = out_q32.clone(); }
        if tag == "G1_simt_host" { g1_host_q32_vecs = out_q32.clone(); }

        let mut sq_t = Vec::with_capacity(7);
        for _ in 0..7 { let t0 = Instant::now(); let _ = eng.run_varlen(&sq_sl, HIDDEN_SIZE, true)?; sq_t.push(t0.elapsed().as_secs_f64() * 1e3); }
        let mut q32_t = Vec::with_capacity(7);
        for _ in 0..7 { let t0 = Instant::now(); let _ = eng.run_varlen(&q32_sl, HIDDEN_SIZE, true)?; q32_t.push(t0.elapsed().as_secs_f64() * 1e3); }
        let mut d24_t = Vec::with_capacity(5);
        for _ in 0..5 { let t0 = Instant::now(); let _ = eng.run_varlen(&d24_sl, HIDDEN_SIZE, true)?; d24_t.push(t0.elapsed().as_secs_f64() * 1e3); }
        let (_att_out, att_q32) = eng.run_varlen_attributed(&q32_sl, HIDDEN_SIZE)?;

        let sq_med = median(&mut sq_t);
        let q32_med = median(&mut q32_t);
        let d24_med = median(&mut d24_t);
        let q32_p95 = pct(&mut q32_t, 0.95);
        let par_fp16 = compare_embeddings(&oracle_q32, &out_q32, HIDDEN_SIZE);
        let vram_delta_mib = (eng.telemetry.free_vram_before_load as f64 - eng.telemetry.free_vram_after_load as f64) / 1048576.0;
        println!(
            "  {:28}: vram_d={:6.1}MiB load={:6.1}ms SQ={:.3}ms Q32={:.3}ms (p95={:.3}ms, {:.0}tok/s) D24={:.3}ms ({:.0}tok/s) cos_fp16={:.5}",
            tag, vram_delta_mib, eng.telemetry.load_ms, sq_med, q32_med, q32_p95,
            q32_toks as f64 / (q32_med * 1e-3), d24_med, d24_toks as f64 / (d24_med * 1e-3), par_fp16.min_cosine
        );
        log_raw(&mut raw_f, "camp01_02_gpu", tag, "q32_graph_ms", q32_med, "ms", json!({"vram_delta_mib": vram_delta_mib}));
        gpu_arms_json.push(json!({
            "arm": tag,
            "telemetry": &eng.telemetry,
            "vram_delta_mib": vram_delta_mib,
            "sq_graph_ms": sq_med,
            "q32_graph_ms": q32_med,
            "q32_p95_ms": q32_p95,
            "q32_tok_per_s": q32_toks as f64 / (q32_med * 1e-3),
            "d24_graph_ms": d24_med,
            "d24_tok_per_s": d24_toks as f64 / (d24_med * 1e-3),
            "stage_attribution_q32_ms": att_q32,
            "parity_vs_fp16": par_fp16,
        }));
    }
    let gate_b_g5_vs_g1 = compare_embeddings(&g1_host_q32_vecs, &g5_host_q32_vecs, HIDDEN_SIZE);
    println!("  Gate B (G5 Tensor Crystal vs G1 C00 SIMT on Q32): min_cos={:.6}", gate_b_g5_vs_g1.min_cosine);

    fs::write(
        deliv.join("ARITHMETIC-ATTRIBUTION.json"),
        serde_json::to_string_pretty(&json!({
            "campaign": "crystallis-c01-arithmetic-crystal-v01",
            "candidates": {
                "C5_blake3": c5_hash,
                "C6B_blake3": c6b_hash,
                "bench_tokens": { "sq": sq_toks, "q32": q32_toks, "d24": d24_toks },
            },
            "g0_sovereign_fp16": {
                "load_ms": sov_load_ms, "sq_ms": g0_sq, "q32_ms": g0_q32, "d24_ms": g0_d24,
                "q32_tok_per_s": q32_toks as f64 / (g0_q32 * 1e-3),
                "d24_tok_per_s": d24_toks as f64 / (g0_d24 * 1e-3),
            },
            "gpu_diagnostic_ladder": gpu_arms_json,
            "gate_b_g5_vs_g1_q32": gate_b_g5_vs_g1,
        }))?,
    )?;

    // === CAMP 03: INTEGER SAFETY AUDIT & CPU CRYSTAL ===
    println!("\n=== CAMP 03: INTEGER SAFETY AUDIT & CPU CRYSTAL ===");
    let safety = audit_integer_safety(&ql_c6b[0].0);
    println!("  Integer Safety: abs_sign_safe={} (max_pair={} <= 32767), cap64_safe={}, cap127_sat={}, nan_iso={}, inf_iso={}, rel_err={:.2e}",
        safety.abs_sign_safe, safety.abs_sign_worst_pair_mag, safety.offset_u_cap64_safe,
        safety.offset_u_cap127_saturates, safety.nan_row_isolated_p2, safety.inf_row_isolated_p2, safety.exhaustive_256_worst_case_rel_err);
    fs::write(deliv.join("INTEGER-SAFETY-RECEIPTS.json"), serde_json::to_string_pretty(&safety)?)?;

    // P0 incumbent ORT CPU Q4F16
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "q4f16") };
    let ort_q4 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(), batch_size: 16, max_length: 1024,
        profile: TextEmbeddingProfile::Native768, prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken, input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::LengthBucketed, execution_provider: OrtExecutionProviderPreference::Cpu,
    })?;
    let _ = ort_q4.embed_texts(&sq_txt)?;
    let mut sq_p0 = Vec::with_capacity(5);
    for _ in 0..5 { let t = Instant::now(); let _ = ort_q4.embed_texts(&sq_txt)?; sq_p0.push(t.elapsed().as_secs_f64() * 1e3); }
    let mut d24_p0 = Vec::with_capacity(3);
    for _ in 0..3 { let t = Instant::now(); let _ = ort_q4.embed_texts(&bench_docs)?; d24_p0.push(t.elapsed().as_secs_f64() * 1e3); }
    drop(ort_q4);
    let p0_sq = median(&mut sq_p0);
    let p0_d24 = median(&mut d24_p0);
    println!("  CPU P0 ORT Q4F16: SQ={:.2}ms D24={:.2}ms ({:.1} tok/s)", p0_sq, p0_d24, d24_toks as f64 / (p0_d24 * 1e-3));

    let mut cpu_rows = Vec::new();
    let mut c01_p1_vecs = Vec::new();
    let mut best_cpu_flavor = C01CpuFlavor::P3I8M4N2;
    let mut best_cpu_d24 = f64::INFINITY;
    let mut best_cpu_layers: Option<Vec<C01PackedLayer>> = None;

    for &flav in &[
        C01CpuFlavor::P1C00I8,
        C01CpuFlavor::P2AuditedI8,
        C01CpuFlavor::P3I8M2N4,
        C01CpuFlavor::P3I8M4N2,
        C01CpuFlavor::P3I8M8N1,
        C01CpuFlavor::P4TileF32M4N2,
        C01CpuFlavor::P5ProjLocalF32,
        C01CpuFlavor::P6PairActLut,
    ] {
        let (layers, active_b) = build_c01_cpu_layers(&ql_c6b, &fp16_layers, flav);
        let mut sc_c = CpuScratch::default();
        let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&layers), &sq_sl, HIDDEN_SIZE, 8, &mut sc_c, None, None);
        let (out_q32, bd_q32) = host_rot.forward_varlen(CpuTrunk::C01Packed(&layers), &q32_sl, HIDDEN_SIZE, 8, &mut sc_c, None, None);
        if flav == C01CpuFlavor::P1C00I8 { c01_p1_vecs = out_q32.clone(); }

        let mut sq_t = Vec::with_capacity(7);
        for _ in 0..7 { let t0 = Instant::now(); let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&layers), &sq_sl, HIDDEN_SIZE, 8, &mut sc_c, None, None); sq_t.push(t0.elapsed().as_secs_f64() * 1e3); }
        let mut q32_t = Vec::with_capacity(5);
        for _ in 0..5 { let t0 = Instant::now(); let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&layers), &q32_sl, HIDDEN_SIZE, 8, &mut sc_c, None, None); q32_t.push(t0.elapsed().as_secs_f64() * 1e3); }
        let mut d24_t = Vec::with_capacity(3);
        // P6 PairActLut is exploratory; run 1 rep on D24 if slow
        let d_reps = if flav == C01CpuFlavor::P6PairActLut { 1 } else { 3 };
        for _ in 0..d_reps { let t0 = Instant::now(); let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&layers), &d24_sl, HIDDEN_SIZE, 8, &mut sc_c, None, None); d24_t.push(t0.elapsed().as_secs_f64() * 1e3); }

        let sq_med = median(&mut sq_t);
        let q32_med = median(&mut q32_t);
        let d24_med = median(&mut d24_t);
        let par_fp16 = compare_embeddings(&oracle_q32, &out_q32, HIDDEN_SIZE);
        let par_p1 = compare_embeddings(&c01_p1_vecs, &out_q32, HIDDEN_SIZE);
        let d24_tok_s = d24_toks as f64 / (d24_med * 1e-3);
        println!(
            "  CPU {:18}: trunk={:.2}MiB SQ={:6.2}ms Q32={:7.2}ms D24={:8.2}ms ({:6.1} tok/s) cos_fp16={:.5} cos_P1={:.6}",
            flav.label(), active_b as f64 / 1048576.0, sq_med, q32_med, d24_med, d24_tok_s, par_fp16.min_cosine, par_p1.min_cosine
        );
        log_raw(&mut raw_f, "camp03_cpu", flav.label(), "d24_tok_per_s", d24_tok_s, "tok/s", json!({"sq_ms": sq_med}));
        if matches!(flav, C01CpuFlavor::P2AuditedI8 | C01CpuFlavor::P3I8M2N4 | C01CpuFlavor::P3I8M4N2 | C01CpuFlavor::P3I8M8N1 | C01CpuFlavor::P4TileF32M4N2)
            && d24_med < best_cpu_d24
        {
            best_cpu_d24 = d24_med;
            best_cpu_flavor = flav;
            best_cpu_layers = Some(layers);
        }
        cpu_rows.push(json!({
            "arm": flav.label(),
            "active_trunk_bytes": active_b,
            "active_trunk_mib": active_b as f64 / 1048576.0,
            "sq_med_ms": sq_med, "q32_med_ms": q32_med, "d24_med_ms": d24_med,
            "d24_tok_per_s": d24_tok_s,
            "q32_breakdown": bd_q32,
            "parity_vs_fp16": par_fp16,
            "parity_vs_c00_p1": par_p1,
        }));
    }
    let best_cpu_layers = best_cpu_layers.unwrap();
    println!("  Selected fastest compact CPU kernel: {} (D24={:.2}ms, {:.1} tok/s)", best_cpu_flavor.label(), best_cpu_d24, d24_toks as f64 / (best_cpu_d24 * 1e-3));

    fs::write(
        deliv.join("CPU-KERNEL-ATLAS.json"),
        serde_json::to_string_pretty(&json!({
            "p0_ort_q4f16": { "sq_ms": p0_sq, "d24_ms": p0_d24, "d24_tok_per_s": d24_toks as f64 / (p0_d24 * 1e-3) },
            "winning_compact_cpu_arm": best_cpu_flavor.label(),
            "cpu_arms": cpu_rows,
        }))?,
    )?;

    fs::write(
        deliv.join("REPRESENTATION-LIFETIME-ATLAS.json"),
        serde_json::to_string_pretty(&json!({
            "note": "Empirical comparison across reconstruction lifetimes (persistent packed vs tile-local MMA vs projection-local decode vs persistent reconstructed FP16) on Q32 (496 rows).",
            "gpu_arms": gpu_arms_json,
            "cpu_arms": cpu_rows,
        }))?,
    )?;

    // === CAMP 05: SEMANTIC ADJUDICATION (507 + 5040 + B3/P3 AGREEMENT + ORRAEA SEAM) ===
    println!("\n=== CAMP 05: SEMANTIC FIDELITY & FROZEN ORRAEA INDEX SEAM ===");
    let spans507 = load_corpus_spans(&hybrid_dir.join("corpus").join("authorized_corpus.json"))?;
    let q_h0 = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_h0.json"))?;
    let sids507: Vec<String> = spans507.iter().map(|s| s.span_id.clone()).collect();
    let dtxt507: Vec<String> = spans507.iter().map(|s| format!("Document: {}", s.text)).collect();
    let qtxt_h0: Vec<String> = q_h0.iter().map(|q| format!("Query: {}", q.text)).collect();
    let qtok_h0 = tokenize_with_prefix(&tok, "", &qtxt_h0)?;
    let dtok_507 = tokenize_with_prefix(&tok, "", &dtxt507)?;

    // Sovereign FP16 oracle on 507
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    let sov507 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(), batch_size: 16, max_length: 1024,
        profile: TextEmbeddingProfile::Native768, prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken, input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::TokenBudgeted, execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let fp16_q_h0: Vec<f32> = sov507.embed_texts(&qtxt_h0)?.into_iter().flatten().collect();
    let fp16_d_507: Vec<f32> = sov507.embed_texts(&dtxt507)?.into_iter().flatten().collect();
    drop(sov507);

    // Load C00 G1 (SIMT) and C01 G5 (Tensor Crystal) on BOTH C5 and C6B!
    let mut eng_c00_c6b = TensorCrystalEngine::load(&ckpt, &ql_c6b, &fp16_layers, &rot_768, &rot_3072, GpuArithMode::G1Simt, GpuEmbedPlacement::HostPinnedAsyncF16, &ptx_dir)?;
    let mut eng_c01_c6b = TensorCrystalEngine::load(&ckpt, &ql_c6b, &fp16_layers, &rot_768, &rot_3072, GpuArithMode::G5TensorCrystal, GpuEmbedPlacement::HostPinnedAsyncF16, &ptx_dir)?;
    let mut eng_c01_c5 = TensorCrystalEngine::load(&ckpt, &ql_c5, &fp16_layers, &rot_768, &rot_3072, GpuArithMode::G5TensorCrystal, GpuEmbedPlacement::HostPinnedAsyncF16, &ptx_dir)?;

    let run_gpu_all = |eng: &mut TensorCrystalEngine, q_toks: &[Vec<u32>], d_toks: &[Vec<u32>]| -> Res<(Vec<f32>, Vec<f32>)> {
        let qsl: Vec<&[u32]> = q_toks.iter().map(Vec::as_slice).collect();
        let qv = eng.run_varlen(&qsl, HIDDEN_SIZE, true)?;
        let mut dv = Vec::with_capacity(d_toks.len() * HIDDEN_SIZE);
        for ch in d_toks.chunks(8) {
            let sl: Vec<&[u32]> = ch.iter().map(Vec::as_slice).collect();
            dv.extend_from_slice(&eng.run_varlen(&sl, HIDDEN_SIZE, true)?);
        }
        Ok((qv, dv))
    };
    let (c00_c6b_q507, c00_c6b_d507) = run_gpu_all(&mut eng_c00_c6b, &qtok_h0, &dtok_507)?;
    let (c01_c6b_q507, c01_c6b_d507) = run_gpu_all(&mut eng_c01_c6b, &qtok_h0, &dtok_507)?;
    let (c01_c5_q507, c01_c5_d507) = run_gpu_all(&mut eng_c01_c5, &qtok_h0, &dtok_507)?;
    drop(eng_c00_c6b);

    // Winning C01 CPU on 507 queries (and docs)
    let mut cpu_q_507 = {
        let qsl: Vec<&[u32]> = qtok_h0.iter().map(Vec::as_slice).collect();
        host_rot.forward_varlen(CpuTrunk::C01Packed(&best_cpu_layers), &qsl, HIDDEN_SIZE, 8, &mut sc, None, None).0
    };
    let mut cpu_d_507 = Vec::with_capacity(dtok_507.len() * HIDDEN_SIZE);
    for ch in dtok_507.chunks(24) {
        let sl: Vec<&[u32]> = ch.iter().map(Vec::as_slice).collect();
        cpu_d_507.extend_from_slice(&host_rot.forward_varlen(CpuTrunk::C01Packed(&best_cpu_layers), &sl, HIDDEN_SIZE, 8, &mut sc, None, None).0);
    }

    // Gate B checks across 768 / 512 / 256
    let gb_q768 = compare_embeddings(&c00_c6b_q507, &c01_c6b_q507, 768);
    let gb_d768 = compare_embeddings(&c00_c6b_d507, &c01_c6b_d507, 768);
    let gb_q512 = compare_embeddings(&slice_and_l2_normalize_mrl(&c00_c6b_q507, 512), &slice_and_l2_normalize_mrl(&c01_c6b_q507, 512), 512);
    let gb_q256 = compare_embeddings(&slice_and_l2_normalize_mrl(&c00_c6b_q507, 256), &slice_and_l2_normalize_mrl(&c01_c6b_q507, 256), 256);
    let gb_cpu_vs_c00 = compare_embeddings(&c00_c6b_q507, &cpu_q_507, 768);
    println!("  Gate B (C01 G5 vs C00 G1, C6B): q768_min={:.6} d768_min={:.6} q512_min={:.6} q256_min={:.6}",
        gb_q768.min_cosine, gb_d768.min_cosine, gb_q512.min_cosine, gb_q256.min_cosine);
    println!("  Gate B (C01 CPU {} vs C00 G1, incl. int8 operand approx): q768_min={:.6}", best_cpu_flavor.label(), gb_cpu_vs_c00.min_cosine);

    // Gate C on 507 + MRL
    let ret_fp16_507 = evaluate_retrieval("FP16", &q_h0, &fp16_q_h0, &fp16_q_h0, &sids507, &fp16_d_507, &fp16_d_507, 768);
    let ret_c00_507 = evaluate_retrieval("C00_G1_C6B", &q_h0, &c00_c6b_q507, &c00_c6b_q507, &sids507, &c00_c6b_d507, &c00_c6b_d507, 768);
    let ret_c01_g5_c6b_507 = evaluate_retrieval("C01_G5_C6B", &q_h0, &c01_c6b_q507, &c00_c6b_q507, &sids507, &c01_c6b_d507, &c00_c6b_d507, 768);
    let ret_c01_g5_c5_507 = evaluate_retrieval("C01_G5_C5", &q_h0, &c01_c5_q507, &fp16_q_h0, &sids507, &c01_c5_d507, &fp16_d_507, 768);
    let ret_c01_cpu_507 = evaluate_retrieval("C01_CPU_C6B", &q_h0, &cpu_q_507, &c00_c6b_q507, &sids507, &cpu_d_507, &c00_c6b_d507, 768);

    // 5040-span H0-Scale + B3/P3 ranking-agreement control
    let spans5040 = load_corpus_spans(&hybrid_dir.join("corpus").join("h0_scale_corpus.json"))?;
    let q_h0s = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_h0_scale.json"))?;
    let sids5040: Vec<String> = spans5040.iter().map(|s| s.span_id.clone()).collect();
    let dtxt5040: Vec<String> = spans5040.iter().map(|s| format!("Document: {}", s.text)).collect();
    let qtxt_h0s: Vec<String> = q_h0s.iter().map(|q| format!("Query: {}", q.text)).collect();
    let qtok_h0s = tokenize_with_prefix(&tok, "", &qtxt_h0s)?;
    let dtok_5040 = tokenize_with_prefix(&tok, "", &dtxt5040)?;

    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    let sov5040 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(), batch_size: 16, max_length: 1024,
        profile: TextEmbeddingProfile::Native768, prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken, input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::TokenBudgeted, execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let fp16_q_h0s: Vec<f32> = sov5040.embed_texts(&qtxt_h0s)?.into_iter().flatten().collect();
    let fp16_d_5040: Vec<f32> = sov5040.embed_texts(&dtxt5040)?.into_iter().flatten().collect();
    drop(sov5040);

    let (c01_g5_q5040, c01_g5_d5040) = run_gpu_all(&mut eng_c01_c6b, &qtok_h0s, &dtok_5040)?;
    let (c01_c5_q5040, c01_c5_d5040) = run_gpu_all(&mut eng_c01_c5, &qtok_h0s, &dtok_5040)?;

    let ret_fp16_5040 = evaluate_retrieval("FP16_5040", &q_h0s, &fp16_q_h0s, &fp16_q_h0s, &sids5040, &fp16_d_5040, &fp16_d_5040, 768);
    let ret_c01_c6b_5040 = evaluate_retrieval("C01_G5_C6B_5040", &q_h0s, &c01_g5_q5040, &fp16_q_h0s, &sids5040, &c01_g5_d5040, &fp16_d_5040, 768);
    let ret_c01_c5_5040 = evaluate_retrieval("C01_G5_C5_5040", &q_h0s, &c01_c5_q5040, &fp16_q_h0s, &sids5040, &c01_c5_d5040, &fp16_d_5040, 768);
    println!("  5040 H0-Scale: FP16 nDCG@10={:.4} | C01_G5_C6B={:.4} (delta={:+.4}, CI=[{:+.4},{:+.4}]) | C01_G5_C5={:.4} (delta={:+.4})",
        ret_fp16_5040.ndcg_at_10, ret_c01_c6b_5040.ndcg_at_10, ret_c01_c6b_5040.ndcg10_delta_vs_ref,
        ret_c01_c6b_5040.ndcg10_ci95_low, ret_c01_c6b_5040.ndcg10_ci95_high,
        ret_c01_c5_5040.ndcg_at_10, ret_c01_c5_5040.ndcg10_delta_vs_ref);

    // B3 + P3 ranking-agreement control (NOT relevance) on 5040 spans
    let q_b3 = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_b3_fresh_dev.json"))?;
    let q_p3 = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_p3_fresh_dev.json"))?;
    let bp_texts: Vec<String> = q_b3.iter().chain(q_p3.iter()).map(|q| format!("Query: {}", q.text)).collect();
    let bp_toks = tokenize_with_prefix(&tok, "", &bp_texts)?;
    let bp_sl: Vec<&[u32]> = bp_toks.iter().map(Vec::as_slice).collect();
    let bp_c01 = eng_c01_c6b.run_varlen(&bp_sl, HIDDEN_SIZE, true)?;
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    let sov_bp = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(), batch_size: 16, max_length: 1024,
        profile: TextEmbeddingProfile::Native768, prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken, input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::TokenBudgeted, execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let bp_fp16: Vec<f32> = sov_bp.embed_texts(&bp_texts)?.into_iter().flatten().collect();
    drop(sov_bp);
    let bp_cos = compare_embeddings(&bp_fp16, &bp_c01, HIDDEN_SIZE);
    let mut top1_ag = 0usize;
    for qi in 0..bp_texts.len() {
        let qf = &bp_fp16[qi * HIDDEN_SIZE..(qi + 1) * HIDDEN_SIZE];
        let qc = &bp_c01[qi * HIDDEN_SIZE..(qi + 1) * HIDDEN_SIZE];
        let mut best_f = (0usize, f32::NEG_INFINITY);
        let mut best_c = (0usize, f32::NEG_INFINITY);
        for di in 0..spans5040.len() {
            let sf: f32 = qf.iter().zip(&fp16_d_5040[di * HIDDEN_SIZE..(di + 1) * HIDDEN_SIZE]).map(|(a, b)| a * b).sum();
            let sc_: f32 = qc.iter().zip(&c01_g5_d5040[di * HIDDEN_SIZE..(di + 1) * HIDDEN_SIZE]).map(|(a, b)| a * b).sum();
            if sf > best_f.1 { best_f = (di, sf); }
            if sc_ > best_c.1 { best_c = (di, sc_); }
        }
        if best_f.0 == best_c.0 { top1_ag += 1; }
    }
    println!("  B3+P3 ranking-agreement control (44 queries vs 5040 spans, not relevance): min_cos={:.5} top1_agree={}/{}", bp_cos.min_cosine, top1_ag, bp_texts.len());

    fs::write(
        deliv.join("SEMANTIC-FIDELITY-ATLAS.json"),
        serde_json::to_string_pretty(&json!({
            "gate_b_c01_g5_vs_c00_g1_c6b": { "q768": gb_q768, "d768": gb_d768, "q512": gb_q512, "q256": gb_q256 },
            "gate_b_c01_cpu_vs_c00_g1_c6b": gb_cpu_vs_c00,
            "gate_c_507": {
                "fp16": ret_fp16_507, "c00_c6b": ret_c00_507,
                "c01_g5_c6b": ret_c01_g5_c6b_507, "c01_g5_c5": ret_c01_g5_c5_507, "c01_cpu_c6b": ret_c01_cpu_507,
            },
            "gate_c_5040": {
                "fp16": ret_fp16_5040, "c01_g5_c6b": ret_c01_c6b_5040, "c01_g5_c5": ret_c01_c5_5040,
            },
            "b3_p3_ranking_agreement_control_not_relevance": {
                "queries": bp_texts.len(), "min_cosine_vs_fp16": bp_cos.min_cosine, "top1_agreement": top1_ag as f64 / bp_texts.len() as f64,
            },
        }))?,
    )?;

    // Frozen ORRÆA index 6-arm seam
    let seam_dir = art_dir.join("seam_stores");
    let (orig_phxe1, orig_tq4, _) = write_isolated_phxe1_and_tq(&seam_dir, "orig_fp16", &fp16_d_507, 768)?;
    let frozen_phxe1 = hybrid_dir.join("indexes/phxe1/jina_v5_nano_q4f16.spans.phxe1");
    let frozen_tq4 = hybrid_dir.join("indexes/phxq1/jina_v5_nano_q4f16.b4.phxq1");
    let mut seam = Vec::new();
    seam.push(eval_orraea_seam_arm("1_Orig_OrigExact", "FP16", "FP16.phxe1", &q_h0, &fp16_q_h0, &fp16_q_h0, &sids507, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam.push(eval_orraea_seam_arm("2_C00_OrigExact", "C00_G1_C6B", "FP16.phxe1", &q_h0, &c00_c6b_q507, &fp16_q_h0, &sids507, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam.push(eval_orraea_seam_arm("3_C01G5_OrigExact", "C01_G5_C6B", "FP16.phxe1", &q_h0, &c01_c6b_q507, &fp16_q_h0, &sids507, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam.push(eval_orraea_seam_arm("4_C01CPU_OrigExact", best_cpu_flavor.label(), "FP16.phxe1", &q_h0, &cpu_q_507, &fp16_q_h0, &sids507, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam.push(eval_orraea_seam_arm("5_Orig_OrigTQ4", "FP16", "FP16.b4.phxq1", &q_h0, &fp16_q_h0, &fp16_q_h0, &sids507, &orig_phxe1, &orig_phxe1, Some(&orig_tq4), 768)?);
    seam.push(eval_orraea_seam_arm("6_C00_FrozenQ4F16_TQ4", "C00_G1_C6B", "frozen_q4f16.b4.phxq1", &q_h0, &c00_c6b_q507, &fp16_q_h0, &sids507, &frozen_phxe1, &orig_phxe1, Some(&frozen_tq4), 768)?);
    seam.push(eval_orraea_seam_arm("7_C01G5_FrozenQ4F16_TQ4", "C01_G5_C6B", "frozen_q4f16.b4.phxq1", &q_h0, &c01_c6b_q507, &fp16_q_h0, &sids507, &frozen_phxe1, &orig_phxe1, Some(&frozen_tq4), 768)?);
    seam.push(eval_orraea_seam_arm("8_C01CPU_FrozenQ4F16_TQ4", best_cpu_flavor.label(), "frozen_q4f16.b4.phxq1", &q_h0, &cpu_q_507, &fp16_q_h0, &sids507, &frozen_phxe1, &orig_phxe1, Some(&frozen_tq4), 768)?);
    fs::write(deliv.join("ORRAEA-COMPATIBILITY.json"), serde_json::to_string_pretty(&json!({"seam_matrix": seam}))?)?;

    // === CAMP 06: BIDIRECTIONAL COEXISTENCE ===
    println!("\n=== CAMP 06: BIDIRECTIONAL COEXISTENCE ===");
    // 1. Measure isolated GPU G5 Q32 rate (over 1.5s) & isolated CPU 4-doc latency
    let d4_sl: Vec<&[u32]> = bd_ids[..4].iter().map(Vec::as_slice).collect();
    let mut iso_cpu_4 = Vec::with_capacity(5);
    for _ in 0..5 {
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&best_cpu_layers), &d4_sl, HIDDEN_SIZE, 8, &mut sc, None, None);
        iso_cpu_4.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    let iso_cpu_ms = median(&mut iso_cpu_4);

    let mut iso_gpu_lat = Vec::with_capacity(50);
    let t_ig = Instant::now();
    for _ in 0..50 {
        let t0 = Instant::now();
        let _ = eng_c01_c6b.run_varlen(&q32_sl, HIDDEN_SIZE, true)?;
        iso_gpu_lat.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    let iso_gpu_bps = 50.0 / t_ig.elapsed().as_secs_f64();
    let iso_gpu_p50 = median(&mut iso_gpu_lat);

    // Concurrent: CPU 4-doc x 5 reps + GPU Q32 continuous
    let stop = Arc::new(AtomicBool::new(false));
    let stop_c = Arc::clone(&stop);
    let q32_owned = bq_ids.clone();
    let gpu_thr = thread::spawn(move || {
        let qsl: Vec<&[u32]> = q32_owned.iter().map(Vec::as_slice).collect();
        let mut lats = Vec::new();
        let t0 = Instant::now();
        while !stop_c.load(Ordering::Relaxed) {
            let ts = Instant::now();
            let _ = eng_c01_c6b.run_varlen(&qsl, HIDDEN_SIZE, true);
            lats.push(ts.elapsed().as_secs_f64() * 1e3);
        }
        (lats.len(), t0.elapsed().as_secs_f64(), lats)
    });
    thread::sleep(std::time::Duration::from_millis(30));
    let mut co_cpu_4 = Vec::with_capacity(5);
    for _ in 0..5 {
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&best_cpu_layers), &d4_sl, HIDDEN_SIZE, 8, &mut sc, None, None);
        co_cpu_4.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    stop.store(true, Ordering::Relaxed);
    let (co_gpu_n, co_gpu_sec, mut co_gpu_lats) = gpu_thr.join().unwrap();
    let co_cpu_ms = median(&mut co_cpu_4);
    let co_gpu_bps = co_gpu_n as f64 / co_gpu_sec;
    let co_gpu_p50 = median(&mut co_gpu_lats);
    println!("  Coexistence CPU + GPU G5: CPU {:.1}->{:.1}ms ({:.3}x) | GPU {:.1}->{:.1} batch/s ({:.3}x)",
        iso_cpu_ms, co_cpu_ms, co_cpu_ms / iso_cpu_ms, iso_gpu_bps, co_gpu_bps, co_gpu_bps / iso_gpu_bps);

    // 2. CPU Retrieval (5040-span dot-product scan) + CPU Embedding coexistence
    let scan_5040 = |q: &[f32], d: &[f32]| -> Vec<f64> {
        let mut lats = Vec::with_capacity(28);
        for qi in 0..28 {
            let t0 = Instant::now();
            let qv = &q[qi * HIDDEN_SIZE..(qi + 1) * HIDDEN_SIZE];
            let mut best = f32::NEG_INFINITY;
            for di in 0..5040 {
                let dv = &d[di * HIDDEN_SIZE..(di + 1) * HIDDEN_SIZE];
                let s: f32 = qv.iter().zip(dv).map(|(a, b)| a * b).sum();
                if s > best { best = s; }
            }
            std::hint::black_box(best);
            lats.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        lats
    };
    let mut iso_ret_lats = scan_5040(&fp16_q_h0s, &fp16_d_5040);
    let iso_ret_p50 = pct(&mut iso_ret_lats, 0.50);
    let iso_ret_p95 = pct(&mut iso_ret_lats, 0.95);

    let stop_r = Arc::new(AtomicBool::new(false));
    let stop_rc = Arc::clone(&stop_r);
    let q_scan_arc = Arc::new(fp16_q_h0s.clone());
    let d_scan_arc = Arc::new(fp16_d_5040.clone());
    let ret_thr = thread::spawn(move || {
        let mut all = Vec::new();
        while !stop_rc.load(Ordering::Relaxed) {
            all.extend(scan_5040(&q_scan_arc, &d_scan_arc));
        }
        all
    });
    let mut co2_cpu = Vec::with_capacity(5);
    for _ in 0..5 {
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::C01Packed(&best_cpu_layers), &d4_sl, HIDDEN_SIZE, 8, &mut sc, None, None);
        co2_cpu.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    stop_r.store(true, Ordering::Relaxed);
    let mut co2_ret = ret_thr.join().unwrap();
    let co2_cpu_ms = median(&mut co2_cpu);
    let co2_ret_p50 = pct(&mut co2_ret, 0.50);
    let co2_ret_p95 = pct(&mut co2_ret, 0.95);
    println!("  Coexistence CPU Embed + CPU Retrieval: Embed {:.1}->{:.1}ms ({:.3}x) | Ret p50 {:.2}->{:.2}ms p95 {:.2}->{:.2}ms",
        iso_cpu_ms, co2_cpu_ms, co2_cpu_ms / iso_cpu_ms, iso_ret_p50, co2_ret_p50, iso_ret_p95, co2_ret_p95);

    let mem_end = current_process_memory()?;
    fs::write(
        deliv.join("COEXISTENCE-ATLAS.json"),
        serde_json::to_string_pretty(&json!({
            "cpu_embed_plus_gpu_g5": {
                "cpu_4doc_isolated_ms": iso_cpu_ms,
                "cpu_4doc_concurrent_ms": co_cpu_ms,
                "cpu_slowdown_ratio": co_cpu_ms / iso_cpu_ms,
                "gpu_q32_isolated_batch_per_s": iso_gpu_bps,
                "gpu_q32_isolated_p50_ms": iso_gpu_p50,
                "gpu_q32_concurrent_batch_per_s": co_gpu_bps,
                "gpu_q32_concurrent_p50_ms": co_gpu_p50,
                "gpu_throughput_retention": co_gpu_bps / iso_gpu_bps,
            },
            "cpu_embed_plus_cpu_retrieval_5040": {
                "cpu_4doc_isolated_ms": iso_cpu_ms,
                "cpu_4doc_concurrent_ms": co2_cpu_ms,
                "retrieval_isolated_p50_ms": iso_ret_p50,
                "retrieval_isolated_p95_ms": iso_ret_p95,
                "retrieval_concurrent_p50_ms": co2_ret_p50,
                "retrieval_concurrent_p95_ms": co2_ret_p95,
            },
            "gpu_generation_arms": "DEFERRED (no independent local LLM generative workload active in this session; not fabricated)",
            "process_memory_end": mem_end,
            "frozen_runtime_selection_policy": {
                "rule": "1) If gpu_busy_with_gen or free_vram_mib < 220 -> C01 CPU (zero VRAM); 2) Else if free_vram_mib < 450 or cold_load_budget_ms < 400 -> C01 GPU G5 HostPinned (~200 MiB VRAM, ~170ms load); 3) Else -> Sovereign CUDA FP16 for bulk batches (M > 32) or C01 GPU G5 for compact VRAM residency.",
            },
        }))?,
    )?;
    let _ = (c01_c5_q5040, c01_c5_d5040, cpu_q_507, cpu_d_507, ret_c01_g5_c5_507, ret_c01_cpu_507);
    println!("C01 full Camps 01-06 suite complete!");
    Ok(())
}
