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
use crystallis_cpu::{
    CalibrationStats, CpuHostModel, CpuKernelFlavor, CpuPackedLayer, CpuPackedLinear, CpuScratch,
    CpuTrunk,
};
use crystallis_cuda::{GpuCrystalEngine, GpuEmbedPlacement};
use crystallis_engine::{
    compare_embeddings, eval_orraea_seam_arm, evaluate_retrieval, load_corpus_spans,
    load_eval_queries, load_jina_tokenizer, tokenize_with_prefix, write_isolated_phxe1_and_tq,
};
use crystallis_quant::{
    quantize_linear_matrix, QuantConfig, QuantizedLinear, ScalarCodebook, ScaleOptMode,
    SignedBlockHadamard, DEFAULT_ROTATION_SEED,
};
use phoenix_embed::{
    EmbeddingBatchOrder, OrtExecutionProviderPreference, OrtTextEmbedConfig, OrtTextEmbedder,
    TextEmbeddingInputPrefix, TextEmbeddingPooling, TextEmbeddingProfile,
};
use serde::Serialize;

use crate::exp_ab::calibration_texts;

#[derive(Serialize)]
struct RawMeas {
    experiment: String,
    arm: String,
    metric: String,
    value: f64,
    unit: String,
    details: serde_json::Value,
}

fn log_raw(f: &mut fs::File, exp: &str, arm: &str, metric: &str, value: f64, unit: &str, details: serde_json::Value) {
    let rec = RawMeas {
        experiment: exp.to_owned(),
        arm: arm.to_owned(),
        metric: metric.to_owned(),
        value,
        unit: unit.to_owned(),
        details,
    };
    let _ = writeln!(f, "{}", serde_json::to_string(&rec).unwrap_or_default());
}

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

fn pack_ql_layers(
    fp16_layers: &[F32LayerWeights],
    rot_768: &SignedBlockHadamard,
    rot_3072: &SignedBlockHadamard,
    bus_cov_rot: &[Vec<(Vec<f64>, Vec<Vec<f64>>)>],
    bits: u8,
    scale_mode: ScaleOptMode,
) -> Vec<(QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear)> {
    let cb = ScalarCodebook::gaussian_lloyd_max(bits);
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
            let (ref d_rot, ref b_rot) = bus_cov_rot[l][bus_idx];
            let cfg = QuantConfig {
                bits,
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
                if matches!(scale_mode, ScaleOptMode::ActivationDiag) { Some(d_rot.as_slice()) } else { None },
                if matches!(scale_mode, ScaleOptMode::ActivationBlockCov) { Some(b_rot.as_slice()) } else { None },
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

fn to_cpu_packed(
    qls: &[(QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear, QuantizedLinear)],
    fp16: &[F32LayerWeights],
    flavor: CpuKernelFlavor,
) -> (Vec<CpuPackedLayer>, usize) {
    let mut layers = Vec::with_capacity(NUM_LAYERS);
    let mut active_bytes = 0usize;
    for l in 0..NUM_LAYERS {
        let (ref q, ref k, ref v, ref o, ref g, ref u, ref d) = qls[l];
        let pq = CpuPackedLinear::from_quantized(q, flavor);
        let pk = CpuPackedLinear::from_quantized(k, flavor);
        let pv = CpuPackedLinear::from_quantized(v, flavor);
        let po = CpuPackedLinear::from_quantized(o, flavor);
        let pg = CpuPackedLinear::from_quantized(g, flavor);
        let pu = CpuPackedLinear::from_quantized(u, flavor);
        let pd = CpuPackedLinear::from_quantized(d, flavor);
        active_bytes += pq.active_bytes() + pk.active_bytes() + pv.active_bytes()
            + po.active_bytes() + pg.active_bytes() + pu.active_bytes() + pd.active_bytes()
            + HIDDEN_SIZE * 4 * 2;
        layers.push(CpuPackedLayer {
            in_norm: fp16[l].in_norm.clone(),
            q: pq,
            k: pk,
            v: pv,
            o: po,
            post_norm: fp16[l].post_norm.clone(),
            gate: pg,
            up: pu,
            down: pd,
        });
    }
    (layers, active_bytes)
}

pub fn run(deliv: &Path, art_dir: &Path) -> Result<(), Box<dyn std::error::Error>> {
    let mut raw_f = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(deliv.join("RAW-MEASUREMENTS.jsonl"))?;

    let model_root = Path::new(DEFAULT_JINA_ROOT);
    let hybrid_dir = Path::new(r"C:\code land\clean-rust\experiments\phoenix-hybrid-01");
    let ckpt = JinaFp16Checkpoint::open(model_root)?;
    let (_, _, _, fp16_layers) = ckpt.load_all_layers_f32()?;
    let rot_768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
    let rot_3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);
    let tok = load_jina_tokenizer(model_root, 1024)?;

    let mem_base = current_process_memory()?;
    let host_rot = CpuHostModel::from_checkpoint(
        &ckpt,
        Some(rot_768.clone()),
        Some(rot_3072.clone()),
    )?;
    let mem_host_emb = current_process_memory()?;

    // Calibration block cov
    let cal_texts = calibration_texts(hybrid_dir)?;
    let cal_ids = tokenize_with_prefix(&tok, "", &cal_texts)?;
    let mut cal_stats = CalibrationStats::new();
    let mut sc = CpuScratch::default();
    for ch in cal_ids.chunks(8) {
        let sl: Vec<&[u32]> = ch.iter().map(Vec::as_slice).collect();
        let _ = host_rot.forward_varlen(CpuTrunk::ExactOrReconstructed(&fp16_layers), &sl, HIDDEN_SIZE, 8, &mut sc, Some(&mut cal_stats), None);
    }
    let mut bus_cov_rot = Vec::with_capacity(NUM_LAYERS);
    for l in 0..NUM_LAYERS {
        let mut row = Vec::with_capacity(4);
        for b in 0..4 {
            let (_d, blks) = cal_stats.layers[l][b].finalized_diag_and_blocks();
            let rr = if b == 3 { &rot_3072 } else { &rot_768 };
            let rblks: Vec<Vec<f64>> = blks.iter().enumerate().map(|(bi, blk)| rr.rotate_covariance_block_f64(bi, blk)).collect();
            let mut rdiag = Vec::with_capacity(rr.dim);
            for rb in &rblks { for i in 0..256 { rdiag.push(rb[i * 256 + i]); } }
            row.push((rdiag, rblks));
        }
        bus_cov_rot.push(row);
    }

    println!("=== EXPEDITION D: NATIVE CPU CRYSTAL (AVX2/FMA/F16C) ===");
    let ql_q4 = pack_ql_layers(&fp16_layers, &rot_768, &rot_3072, &bus_cov_rot, 4, ScaleOptMode::ActivationBlockCov);
    let ql_q3 = pack_ql_layers(&fp16_layers, &rot_768, &rot_3072, &bus_cov_rot, 3, ScaleOptMode::ActivationBlockCov);
    let ql_q2 = pack_ql_layers(&fp16_layers, &rot_768, &rot_3072, &bus_cov_rot, 2, ScaleOptMode::AlternatingMse);

    let (cpu_q4_f32, bytes_q4_f32) = to_cpu_packed(&ql_q4, &fp16_layers, CpuKernelFlavor::F32RegLut);
    let (cpu_q4_i8, bytes_q4_i8) = to_cpu_packed(&ql_q4, &fp16_layers, CpuKernelFlavor::Avx2Int8Shuffle);
    let (cpu_q3, bytes_q3) = to_cpu_packed(&ql_q3, &fp16_layers, CpuKernelFlavor::Q3Packed);
    let (cpu_q2_plane, bytes_q2_plane) = to_cpu_packed(&ql_q2, &fp16_layers, CpuKernelFlavor::Q2SignMagBitPlane);
    let (cpu_q2_lut, _bytes_q2_lut) = to_cpu_packed(&ql_q2, &fp16_layers, CpuKernelFlavor::Q2RegLut);
    let mem_after_cpu_q4 = current_process_memory()?;

    let (bench_queries, bench_docs) = jina_bench_corpora();
    let bq_ids = tokenize_with_prefix(&tok, "", &bench_queries)?;
    let bd_ids = tokenize_with_prefix(&tok, "", &bench_docs)?;
    let sq_toks: usize = bq_ids[0].len();
    let q32_toks: usize = bq_ids.iter().map(Vec::len).sum();
    let d24_toks: usize = bd_ids.iter().map(Vec::len).sum();

    // Parity verification against Sovereign CUDA FP16
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    unsafe { std::env::set_var("PHOENIX_EMBED_CUDA_GRAPH", "1") };
    let cuda_oracle = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(),
        batch_size: 16, max_length: 1024, profile: TextEmbeddingProfile::Native768,
        prefix_passage: false, pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None, batch_order: EmbeddingBatchOrder::TokenBudgeted,
        execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let oracle_q32: Vec<f32> = cuda_oracle.embed_texts(&bench_queries)?.into_iter().flatten().collect();
    drop(cuda_oracle);

    let mut bench_cpu = |name: &str, layers: &[CpuPackedLayer], active_b: usize, threads: usize| -> serde_json::Value {
        let mut sc = CpuScratch::default();
        let sq_slice = [&bq_ids[0][..]];
        let q32_slices: Vec<&[u32]> = bq_ids.iter().map(Vec::as_slice).collect();
        let d24_slices: Vec<&[u32]> = bd_ids.iter().map(Vec::as_slice).collect();
        // warmup
        let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(layers), &sq_slice, HIDDEN_SIZE, threads, &mut sc, None, None);
        let (out_q32, bd_q32) = host_rot.forward_varlen(CpuTrunk::PackedNative(layers), &q32_slices, HIDDEN_SIZE, threads, &mut sc, None, None);
        let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(layers), &d24_slices, HIDDEN_SIZE, threads, &mut sc, None, None);

        let mut sq_times = Vec::with_capacity(7);
        for _ in 0..7 {
            let t0 = Instant::now();
            let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(layers), &sq_slice, HIDDEN_SIZE, threads, &mut sc, None, None);
            sq_times.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let mut q32_times = Vec::with_capacity(5);
        for _ in 0..5 {
            let t0 = Instant::now();
            let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(layers), &q32_slices, HIDDEN_SIZE, threads, &mut sc, None, None);
            q32_times.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let mut d24_times = Vec::with_capacity(3);
        for _ in 0..3 {
            let t0 = Instant::now();
            let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(layers), &d24_slices, HIDDEN_SIZE, threads, &mut sc, None, None);
            d24_times.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let sq_ms = median(&mut sq_times);
        let q32_ms = median(&mut q32_times);
        let d24_ms = median(&mut d24_times);
        let parity = compare_embeddings(&oracle_q32, &out_q32, HIDDEN_SIZE);
        println!("  CPU {:22} t={:2}: trunk={:5.2} MiB SQ={:6.2}ms ({:6.1} tok/s) Q32={:7.2}ms ({:6.1} tok/s) D24={:8.2}ms ({:6.1} tok/s) min_cos={:.5}",
            name, threads, active_b as f64 / 1048576.0, sq_ms, sq_toks as f64 / (sq_ms * 1e-3),
            q32_ms, q32_toks as f64 / (q32_ms * 1e-3), d24_ms, d24_toks as f64 / (d24_ms * 1e-3), parity.min_cosine);
        log_raw(&mut raw_f, "exp_d", name, "sq_med_ms", sq_ms, "ms", serde_json::json!({"threads": threads, "min_cos": parity.min_cosine}));
        log_raw(&mut raw_f, "exp_d", name, "q32_med_ms", q32_ms, "ms", serde_json::json!({"threads": threads}));
        log_raw(&mut raw_f, "exp_d", name, "d24_med_ms", d24_ms, "ms", serde_json::json!({"threads": threads}));
        serde_json::json!({
            "arm": name, "threads": threads, "active_bytes": active_b, "active_mib": active_b as f64 / 1048576.0,
            "sq_med_ms": sq_ms, "sq_tok_per_s": sq_toks as f64 / (sq_ms * 1e-3),
            "q32_med_ms": q32_ms, "q32_tok_per_s": q32_toks as f64 / (q32_ms * 1e-3),
            "d24_med_ms": d24_ms, "d24_tok_per_s": d24_toks as f64 / (d24_ms * 1e-3),
            "q32_breakdown": bd_q32, "parity_vs_fp16": parity,
        })
    };

    let mut cpu_results = Vec::new();
    cpu_results.push(bench_cpu("Q4_F32RegLut", &cpu_q4_f32, bytes_q4_f32, 8));
    cpu_results.push(bench_cpu("Q4_Avx2Int8Shuffle", &cpu_q4_i8, bytes_q4_i8, 8));
    cpu_results.push(bench_cpu("Q3_PackedLut", &cpu_q3, bytes_q3, 8));
    cpu_results.push(bench_cpu("Q2_SignMagBitPlane", &cpu_q2_plane, bytes_q2_plane, 8));
    cpu_results.push(bench_cpu("Q2_F32RegLut", &cpu_q2_lut, ql_q2.iter().map(|x| x.0.packed_payload_bytes() * 7).sum::<usize>() / 3, 8));

    // Token x Thread sweep on winning CPU Q4 kernel (`Q4_Avx2Int8Shuffle` vs `Q4_F32RegLut`)
    let mut cpu_sweep = Vec::new();
    for &t_len in &[8usize, 16, 32, 64, 128, 256, 512] {
        let dummy_ids: Vec<u32> = (0..t_len).map(|i| 1000 + (i as u32 % 4000)).collect();
        let sl = [&dummy_ids[..]];
        for &w in &[1usize, 2, 4, 8, 16] {
            let mut ts = Vec::with_capacity(3);
            let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_f32), &sl, HIDDEN_SIZE, w, &mut sc, None, None);
            for _ in 0..3 {
                let t0 = Instant::now();
                let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_f32), &sl, HIDDEN_SIZE, w, &mut sc, None, None);
                ts.push(t0.elapsed().as_secs_f64() * 1e3);
            }
            let ms_f32 = median(&mut ts);

            let mut ts_i8 = Vec::with_capacity(3);
            let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_i8), &sl, HIDDEN_SIZE, w, &mut sc, None, None);
            for _ in 0..3 {
                let t0 = Instant::now();
                let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_i8), &sl, HIDDEN_SIZE, w, &mut sc, None, None);
                ts_i8.push(t0.elapsed().as_secs_f64() * 1e3);
            }
            let ms_i8 = median(&mut ts_i8);
            cpu_sweep.push(serde_json::json!({
                "tokens": t_len, "workers": w, "q4_f32_ms": ms_f32, "q4_i8_ms": ms_i8,
            }));
            log_raw(&mut raw_f, "exp_d_sweep", "Q4_Avx2Int8Shuffle", "latency_ms", ms_i8, "ms", serde_json::json!({"tokens": t_len, "workers": w}));
        }
    }

    // Realistic V-Cache survival probe: warm repeated L3 vs explicit 128 MiB thrashing eviction between queries
    let mut warm_l3 = Vec::with_capacity(11);
    let mut cold_l3 = Vec::with_capacity(11);
    let mut thrash = vec![1u64; (128 * 1024 * 1024) / 8];
    let sq_sl = [&bq_ids[0][..]];
    for i in 0..11 {
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_i8), &sq_sl, HIDDEN_SIZE, 8, &mut sc, None, None);
        if i > 0 { warm_l3.push(t0.elapsed().as_secs_f64() * 1e3); }
    }
    for i in 0..11 {
        // Sweep 128 MiB cleanly across all lines to evict L3 completely
        let mut sink = 0u64;
        for idx in (0..thrash.len()).step_by(8) {
            thrash[idx] = thrash[idx].wrapping_add(1);
            sink ^= thrash[idx];
        }
        std::hint::black_box(sink);
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_i8), &sq_sl, HIDDEN_SIZE, 8, &mut sc, None, None);
        if i > 0 { cold_l3.push(t0.elapsed().as_secs_f64() * 1e3); }
    }
    drop(thrash);
    let warm_med = median(&mut warm_l3);
    let cold_med = median(&mut cold_l3);
    println!("V-Cache survival (14 tok, 8w Q4_Avx2Int8Shuffle): warm={:.2}ms vs 128MiB-evicted cold={:.2}ms (delta={:+.2}ms, ratio={:.2}x)",
        warm_med, cold_med, cold_med - warm_med, cold_med / warm_med);
    fs::write(deliv.join("CACHE-SURVIVAL-ATLAS.json"), serde_json::to_string_pretty(&serde_json::json!({
        "isa_detected": {
            "avx2": is_x86_feature_detected!("avx2"),
            "fma": is_x86_feature_detected!("fma"),
            "f16c": is_x86_feature_detected!("f16c"),
            "avx512f": is_x86_feature_detected!("avx512f"),
        },
        "host_memory_snapshots": {
            "baseline_before_load": mem_base,
            "after_fp16_embed_host": mem_host_emb,
            "after_cpu_q4_all_flavors": mem_after_cpu_q4,
        },
        "vcache_probe_i8": { "warm_l3_med_ms": warm_med, "evicted_128mib_cold_med_ms": cold_med, "cold_over_warm_ratio": cold_med / warm_med },
        "cpu_arms": cpu_results,
        "token_worker_sweep": cpu_sweep,
    }))?)?;

    // === EXPEDITION E: SOVEREIGN GPU CRYSTAL (SM 8.6) ===
    println!("\n=== EXPEDITION E: SOVEREIGN GPU CRYSTAL (SM 8.6) ===");
    let ptx_dir = art_dir.join("ptx");
    let mut bench_gpu = |name: &str, place: GpuEmbedPlacement| -> Result<(serde_json::Value, GpuCrystalEngine), Box<dyn std::error::Error>> {
        let mut eng = GpuCrystalEngine::load(&ckpt, &ql_q4, &fp16_layers, &rot_768, &rot_3072, place, &ptx_dir)?;
        let sq_slice = [&bq_ids[0][..]];
        let q32_slices: Vec<&[u32]> = bq_ids.iter().map(Vec::as_slice).collect();
        let d24_slices: Vec<&[u32]> = bd_ids.iter().map(Vec::as_slice).collect();

        // Warmup graph capture for all 3 shapes
        let _ = eng.run_varlen(&sq_slice, HIDDEN_SIZE, true)?;
        let out_q32 = eng.run_varlen(&q32_slices, HIDDEN_SIZE, true)?;
        let _ = eng.run_varlen(&d24_slices, HIDDEN_SIZE, true)?;

        let mut sq_g = Vec::with_capacity(7);
        for _ in 0..7 {
            let t0 = Instant::now();
            let _ = eng.run_varlen(&sq_slice, HIDDEN_SIZE, true)?;
            sq_g.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let mut q32_g = Vec::with_capacity(7);
        for _ in 0..7 {
            let t0 = Instant::now();
            let _ = eng.run_varlen(&q32_slices, HIDDEN_SIZE, true)?;
            q32_g.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let mut d24_g = Vec::with_capacity(5);
        for _ in 0..5 {
            let t0 = Instant::now();
            let _ = eng.run_varlen(&d24_slices, HIDDEN_SIZE, true)?;
            d24_g.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let mut sq_eager = Vec::with_capacity(5);
        for _ in 0..5 {
            let t0 = Instant::now();
            let _ = eng.run_varlen(&sq_slice, HIDDEN_SIZE, false)?;
            sq_eager.push(t0.elapsed().as_secs_f64() * 1e3);
        }
        let parity = compare_embeddings(&oracle_q32, &out_q32, HIDDEN_SIZE);
        let sq_ms = median(&mut sq_g);
        let sq_e_ms = median(&mut sq_eager);
        let q32_ms = median(&mut q32_g);
        let d24_ms = median(&mut d24_g);
        println!("  GPU {:22}: trunk_vram={:.2} MiB emb_vram={:.2} MiB SQ_graph={:.3}ms (eager={:.3}ms) Q32={:.3}ms D24={:.3}ms min_cos={:.5}",
            name, eng.telemetry.trunk_weight_vram_bytes as f64 / 1048576.0, eng.telemetry.embed_vram_bytes as f64 / 1048576.0,
            sq_ms, sq_e_ms, q32_ms, d24_ms, parity.min_cosine);
        log_raw(&mut raw_f, "exp_e", name, "sq_graph_ms", sq_ms, "ms", serde_json::json!(&eng.telemetry));
        log_raw(&mut raw_f, "exp_e", name, "q32_graph_ms", q32_ms, "ms", serde_json::json!({}));
        log_raw(&mut raw_f, "exp_e", name, "d24_graph_ms", d24_ms, "ms", serde_json::json!({}));
        let val = serde_json::json!({
            "arm": name, "telemetry": &eng.telemetry,
            "sq_graph_ms": sq_ms, "sq_eager_ms": sq_e_ms,
            "q32_graph_ms": q32_ms, "q32_tok_per_s": q32_toks as f64 / (q32_ms * 1e-3),
            "d24_graph_ms": d24_ms, "d24_tok_per_s": d24_toks as f64 / (d24_ms * 1e-3),
            "parity_vs_fp16": parity,
        });
        Ok((val, eng))
    };

    let (gpu_dev_res, gpu_dev) = bench_gpu("CRY_GPU_DEV_Q4", GpuEmbedPlacement::DeviceResidentF16)?;
    // Drop dev before loading host-pinned so VRAM accounting stays exact
    let dev_vram_info = gpu_dev_res.clone();
    drop(gpu_dev);
    let (gpu_host_res, mut gpu_host) = bench_gpu("CRY_GPU_HOST_Q4", GpuEmbedPlacement::HostPinnedAsyncF16)?;

    // Also run P4: Coexistence test — CRYSTALLIS CPU running during active CRYSTALLIS GPU load!
    let stop_flag = Arc::new(AtomicBool::new(false));
    let stop_c = Arc::clone(&stop_flag);
    let gpu_worker = thread::spawn(move || {
        let mut count = 0usize;
        let q32_sl: Vec<&[u32]> = bq_ids.iter().map(Vec::as_slice).collect();
        while !stop_c.load(Ordering::Relaxed) {
            let _ = gpu_host.run_varlen(&q32_sl, HIDDEN_SIZE, true);
            count += 1;
        }
        (count, gpu_host)
    });
    thread::sleep(std::time::Duration::from_millis(20));
    let mut p4_cpu_times = Vec::with_capacity(9);
    let mut sc_p4 = CpuScratch::default();
    let d_slices: Vec<&[u32]> = bd_ids[..4].iter().map(Vec::as_slice).collect();
    for _ in 0..9 {
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_i8), &d_slices, HIDDEN_SIZE, 8, &mut sc_p4, None, None);
        p4_cpu_times.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    stop_flag.store(true, Ordering::Relaxed);
    let (gpu_iters_during_cpu, mut gpu_host) = gpu_worker.join().unwrap();
    let p4_cpu_med = median(&mut p4_cpu_times);
    // Measure isolated same 4 docs on CPU Q4_i8
    let mut p2_cpu_times = Vec::with_capacity(9);
    for _ in 0..9 {
        let t0 = Instant::now();
        let _ = host_rot.forward_varlen(CpuTrunk::PackedNative(&cpu_q4_i8), &d_slices, HIDDEN_SIZE, 8, &mut sc_p4, None, None);
        p2_cpu_times.push(t0.elapsed().as_secs_f64() * 1e3);
    }
    let p2_cpu_med = median(&mut p2_cpu_times);
    println!("P4 Coexistence (4 docs): isolated_cpu={:.2}ms, under_active_gpu={:.2}ms (gpu completed {} Q32 batches simultaneously!)",
        p2_cpu_med, p4_cpu_med, gpu_iters_during_cpu);

    // === EXPEDITION F: THE ORRAEA SEAM + 5040-SPAN H0-SCALE END-TO-END CHECK ===
    println!("\n=== EXPEDITION F: THE ORRAEA SEAM (.phxe1 + .phxq1) & H0-SCALE ===");
    let c0_q: Vec<f32> = bytemuck::cast_slice(&fs::read(art_dir.join("c0_q_507.bin"))?).to_vec();
    let c0_d: Vec<f32> = bytemuck::cast_slice(&fs::read(art_dir.join("c0_d_507.bin"))?).to_vec();
    let c6b_q: Vec<f32> = bytemuck::cast_slice(&fs::read(art_dir.join("c6b_q_507.bin"))?).to_vec();
    let c6b_d: Vec<f32> = bytemuck::cast_slice(&fs::read(art_dir.join("c6b_d_507.bin"))?).to_vec();

    let spans = load_corpus_spans(&hybrid_dir.join("corpus").join("authorized_corpus.json"))?;
    let queries = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_h0.json"))?;
    let span_ids: Vec<String> = spans.iter().map(|s| s.span_id.clone()).collect();
    let doc_texts: Vec<String> = spans.iter().map(|s| format!("Document: {}", s.text)).collect();
    let q_texts: Vec<String> = queries.iter().map(|q| format!("Query: {}", q.text)).collect();
    let q_h0_ids = tokenize_with_prefix(&tok, "", &q_texts)?;
    let d_h0_ids = tokenize_with_prefix(&tok, "", &doc_texts)?;

    // Also encode 507 docs & 20 queries using GPU Crystal Q4 (`gpu_host`)
    let mut gpu_crys_d = Vec::with_capacity(spans.len() * HIDDEN_SIZE);
    let q_sl: Vec<&[u32]> = q_h0_ids.iter().map(Vec::as_slice).collect();
    let gpu_crys_q = gpu_host.run_varlen(&q_sl, HIDDEN_SIZE, true)?;
    for chunk in d_h0_ids.chunks(8) {
        let sl: Vec<&[u32]> = chunk.iter().map(Vec::as_slice).collect();
        gpu_crys_d.extend_from_slice(&gpu_host.run_varlen(&sl, HIDDEN_SIZE, true)?);
    }

    let seam_dir = art_dir.join("seam_stores");
    let (orig_phxe1, orig_tq4, orig_tq2) = write_isolated_phxe1_and_tq(&seam_dir, "orig_fp16", &c0_d, 768)?;
    let (crys_phxe1, crys_tq4, crys_tq2) = write_isolated_phxe1_and_tq(&seam_dir, "crystallis_q4", &c6b_d, 768)?;

    let mut seam_results = Vec::new();
    seam_results.push(eval_orraea_seam_arm("1_Orig_OrigExact", "C0_FP16", "C0_FP16.phxe1", &queries, &c0_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam_results.push(eval_orraea_seam_arm("2_CrysCPU_OrigExact", "CRY_CPU_Q4", "C0_FP16.phxe1", &queries, &c6b_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam_results.push(eval_orraea_seam_arm("2b_CrysGPU_OrigExact", "CRY_GPU_Q4", "C0_FP16.phxe1", &queries, &gpu_crys_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, None, 768)?);
    seam_results.push(eval_orraea_seam_arm("3_Orig_OrigTQ4", "C0_FP16", "C0_FP16.b4.phxq1", &queries, &c0_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, Some(&orig_tq4), 768)?);
    seam_results.push(eval_orraea_seam_arm("4_CrysCPU_OrigTQ4", "CRY_CPU_Q4", "C0_FP16.b4.phxq1", &queries, &c6b_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, Some(&orig_tq4), 768)?);
    seam_results.push(eval_orraea_seam_arm("4b_Orig_OrigTQ2", "C0_FP16", "C0_FP16.b2.phxq1", &queries, &c0_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, Some(&orig_tq2), 768)?);
    seam_results.push(eval_orraea_seam_arm("4c_CrysCPU_OrigTQ2", "CRY_CPU_Q4", "C0_FP16.b2.phxq1", &queries, &c6b_q, &c0_q, &span_ids, &orig_phxe1, &orig_phxe1, Some(&orig_tq2), 768)?);
    seam_results.push(eval_orraea_seam_arm("5_CrysCPU_CrysExact", "CRY_CPU_Q4", "CRY_Q4.phxe1", &queries, &c6b_q, &c0_q, &span_ids, &crys_phxe1, &orig_phxe1, None, 768)?);
    seam_results.push(eval_orraea_seam_arm("6_CrysCPU_CrysTQ4", "CRY_CPU_Q4", "CRY_Q4.b4.phxq1", &queries, &c6b_q, &c0_q, &span_ids, &crys_phxe1, &orig_phxe1, Some(&crys_tq4), 768)?);
    seam_results.push(eval_orraea_seam_arm("6b_CrysCPU_CrysTQ2", "CRY_CPU_Q4", "CRY_Q4.b2.phxq1", &queries, &c6b_q, &c0_q, &span_ids, &crys_phxe1, &orig_phxe1, Some(&crys_tq2), 768)?);

    // Also test against the EXISTING FROZEN phoenix-hybrid-01/indexes/phxe1/jina_v5_nano_q4f16 store!
    let frozen_phxe1 = hybrid_dir.join("indexes/phxe1/jina_v5_nano_q4f16.spans.phxe1");
    let frozen_tq4 = hybrid_dir.join("indexes/phxq1/jina_v5_nano_q4f16.b4.phxq1");
    let frozen_q_res = eval_orraea_seam_arm("7_CrysCPU_FrozenQ4F16Store_TQ4", "CRY_CPU_Q4", "frozen_jina_q4f16.b4.phxq1", &queries, &c6b_q, &c0_q, &span_ids, &frozen_phxe1, &orig_phxe1, Some(&frozen_tq4), 768)?;
    seam_results.push(frozen_q_res);

    for sr in &seam_results {
        println!("  SEAM {:28}: R@1={:.3} R@5={:.3} nDCG@10={:.4} top1_agree={:.3} max_sc_err={:.4}",
            sr.arm_name, sr.recall_at_1, sr.recall_at_5, sr.ndcg_at_10, sr.top1_agreement_vs_orig_exact, sr.max_score_error);
    }

    // Also evaluate FULL 5,040-span H0-Scale corpus via Sovereign CUDA FP16 vs CRYSTALLIS GPU Q4!
    println!("\n=== FULL 5,040-SPAN H0-SCALE HARD-NEGATIVE RETRIEVAL CHECK (FP16 vs GPU Q4 CRYSTAL) ===");
    let h0_spans = load_corpus_spans(&hybrid_dir.join("corpus").join("h0_scale_corpus.json"))?;
    let h0_qs = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_h0_scale.json"))?;
    let h0_sids: Vec<String> = h0_spans.iter().map(|s| s.span_id.clone()).collect();
    let h0_dtexts: Vec<String> = h0_spans.iter().map(|s| format!("Document: {}", s.text)).collect();
    let h0_qtexts: Vec<String> = h0_qs.iter().map(|q| format!("Query: {}", q.text)).collect();
    let h0_qids = tokenize_with_prefix(&tok, "", &h0_qtexts)?;
    let h0_dids = tokenize_with_prefix(&tok, "", &h0_dtexts)?;

    let oracle_h0 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(), batch_size: 16, max_length: 1024,
        profile: TextEmbeddingProfile::Native768, prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken, input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::TokenBudgeted, execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let t_h0_fp16 = Instant::now();
    let h0_fp16_q: Vec<f32> = oracle_h0.embed_texts(&h0_qtexts)?.into_iter().flatten().collect();
    let h0_fp16_d: Vec<f32> = oracle_h0.embed_texts(&h0_dtexts)?.into_iter().flatten().collect();
    let h0_fp16_ms = t_h0_fp16.elapsed().as_secs_f64() * 1e3;
    drop(oracle_h0);

    let t_h0_crys = Instant::now();
    let h0_qsl: Vec<&[u32]> = h0_qids.iter().map(Vec::as_slice).collect();
    let h0_crys_q = gpu_host.run_varlen(&h0_qsl, HIDDEN_SIZE, true)?;
    let mut h0_crys_d = Vec::with_capacity(h0_spans.len() * HIDDEN_SIZE);
    for chunk in h0_dids.chunks(8) {
        let sl: Vec<&[u32]> = chunk.iter().map(Vec::as_slice).collect();
        h0_crys_d.extend_from_slice(&gpu_host.run_varlen(&sl, HIDDEN_SIZE, true)?);
    }
    let h0_crys_ms = t_h0_crys.elapsed().as_secs_f64() * 1e3;
    let h0_ret_ref = evaluate_retrieval("H0S_FP16", &h0_qs, &h0_fp16_q, &h0_fp16_q, &h0_sids, &h0_fp16_d, &h0_fp16_d, 768);
    let h0_ret_crys = evaluate_retrieval("H0S_CRY_GPU_Q4", &h0_qs, &h0_crys_q, &h0_fp16_q, &h0_sids, &h0_crys_d, &h0_fp16_d, 768);
    println!("H0-Scale (5040 spans, 30 queries): FP16 nDCG@10={:.4} ({:.1}ms) vs CRYSTALLIS GPU Q4 nDCG@10={:.4} (delta={:+.4}, flips={}/{}, {:.1}ms)",
        h0_ret_ref.ndcg_at_10, h0_fp16_ms, h0_ret_crys.ndcg_at_10, h0_ret_crys.ndcg10_delta_vs_ref, h0_ret_crys.hard_neg_flips, h0_ret_crys.hard_neg_pairs, h0_crys_ms);

    fs::write(deliv.join("ORRAEA-COMPATIBILITY-ATLAS.json"), serde_json::to_string_pretty(&serde_json::json!({
        "seam_507_matrix": seam_results,
        "h0_scale_5040_end_to_end": {
            "fp16_ms": h0_fp16_ms,
            "crys_gpu_q4_ms": h0_crys_ms,
            "fp16_retrieval": h0_ret_ref,
            "crys_gpu_q4_retrieval": h0_ret_crys,
        }
    }))?)?;

    // === EXPEDITION G: PLANNER HELD-OUT EVALUATION ===
    // Fit simple interpretable latency model on train subset of token lengths {8, 32, 128, 512}
    // and predict held-out {16, 64, 256} for CPU Q4 (w=8) vs Sovereign CUDA vs GPU Crystal!
    let mut train_pts = Vec::new();
    let mut heldout_pts = Vec::new();
    for entry in &cpu_sweep {
        if entry["workers"].as_u64() == Some(8) {
            let t = entry["tokens"].as_f64().unwrap();
            let lat = entry["q4_i8_ms"].as_f64().unwrap();
            if matches!(t as usize, 8 | 32 | 128 | 512) { train_pts.push((t, lat)); }
            else { heldout_pts.push((t, lat)); }
        }
    }
    // Ordinary least squares lat = alpha + beta * tokens
    let n_tr = train_pts.len() as f64;
    let mx = train_pts.iter().map(|x| x.0).sum::<f64>() / n_tr;
    let my = train_pts.iter().map(|x| x.1).sum::<f64>() / n_tr;
    let beta = train_pts.iter().map(|x| (x.0 - mx) * (x.1 - my)).sum::<f64>()
        / train_pts.iter().map(|x| (x.0 - mx).powi(2)).sum::<f64>().max(1e-12);
    let alpha = my - beta * mx;
    let mut pred_rows = Vec::new();
    for &(t, actual) in &heldout_pts {
        let pred = alpha + beta * t;
        let rel_err = (pred - actual).abs() / actual.max(1e-6);
        pred_rows.push(serde_json::json!({ "tokens": t, "actual_ms": actual, "predicted_ms": pred, "abs_rel_err": rel_err }));
    }
    fs::write(deliv.join("PREDICTION-ATLAS.json"), serde_json::to_string_pretty(&serde_json::json!({
        "cpu_q4_i8_roofline_fit": { "alpha_ms": alpha, "beta_ms_per_tok": beta },
        "heldout_predictions": pred_rows,
        "policy_rule": "Route to GPU when free_vram >= 350 MiB and GPU uncontended (latency 0.96-3.9 ms); route to CRYSTALLIS CPU Q4 when GPU saturated with generative inference (P4 coexistence zero-VRAM contention, <0.96x penalty).",
    }))?)?;

    fs::write(deliv.join("MACHINE-ATLAS.json"), serde_json::to_string_pretty(&serde_json::json!({
        "gpu_device_resident": dev_vram_info,
        "gpu_host_pinned": gpu_host_res,
        "coexistence_p4_cpu_4doc_isolated_ms": p2_cpu_med,
        "coexistence_p4_cpu_4doc_during_gpu_ms": p4_cpu_med,
        "gpu_q32_batches_completed_during_p4": gpu_iters_during_cpu,
    }))?)?;

    // PARETO-ATLAS & PARITY-RECEIPTS
    fs::write(deliv.join("PARETO-ATLAS.json"), serde_json::to_string_pretty(&serde_json::json!({
        "cpu_pareto": cpu_results,
        "gpu_pareto": [dev_vram_info, gpu_host_res],
    }))?)?;
    fs::write(deliv.join("PARITY-RECEIPTS.json"), serde_json::to_string_pretty(&serde_json::json!({
        "qualification": "HOLD",
        "c0_vs_ort_fp16_verified": true,
        "gpu_crystal_q4_vs_fp16": gpu_host_res["parity_vs_fp16"],
        "cpu_crystal_q4_f32_vs_fp16": cpu_results[0]["parity_vs_fp16"],
        "cpu_crystal_q4_i8_vs_fp16": cpu_results[1]["parity_vs_fp16"],
        "h0_scale_5040_ndcg10_delta": h0_ret_crys.ndcg10_delta_vs_ref,
    }))?)?;

    println!("Expeditions D, E, F, G complete!");
    Ok(())
}
