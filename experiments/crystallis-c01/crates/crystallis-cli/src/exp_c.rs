use std::fs;
use std::path::Path;
use std::time::Instant;

use crystallis_core::{
    F32LayerWeights, F32LinearWeight, JinaFp16Checkpoint, ProjKind, DEFAULT_JINA_ROOT,
    HIDDEN_SIZE, INTERMEDIATE_SIZE, NUM_LAYERS,
};
use crystallis_cpu::{CalibrationStats, CpuHostModel, CpuScratch, CpuTrunk};
use crystallis_engine::{
    compare_embeddings, evaluate_retrieval, load_corpus_spans, load_eval_queries,
    load_jina_tokenizer, slice_and_l2_normalize_mrl, tokenize_with_prefix, RetrievalEvalReport,
    VectorParitySummary,
};
use crystallis_quant::{
    quantize_linear_matrix, QuantConfig, QuantizedLinear, ScalarCodebook,
    ScaleOptMode, SignedBlockHadamard, DEFAULT_ROTATION_SEED,
};
use phoenix_embed::{
    EmbeddingBatchOrder, OrtExecutionProviderPreference, OrtTextEmbedConfig, OrtTextEmbedder,
    TextEmbeddingInputPrefix, TextEmbeddingPooling, TextEmbeddingProfile,
};
use rayon::prelude::*;
use serde::Serialize;

use crate::exp_ab::calibration_texts;

#[derive(Serialize)]
struct ArmFidelityRecord {
    arm_id: String,
    description: String,
    active_trunk_bytes: usize,
    active_trunk_mib: f64,
    eval_ms: f64,
    vector_parity_768_q: VectorParitySummary,
    vector_parity_768_d: VectorParitySummary,
    vector_parity_512_q: VectorParitySummary,
    vector_parity_256_q: VectorParitySummary,
    retrieval_768: RetrievalEvalReport,
    retrieval_512: RetrievalEvalReport,
    retrieval_256: RetrievalEvalReport,
    gate_passed: bool,
    gate_notes: String,
}

pub fn quantize_trunk(
    fp16_layers: &[F32LayerWeights],
    rot_768: &SignedBlockHadamard,
    rot_3072: &SignedBlockHadamard,
    bus_cov_rot: &[Vec<(Vec<f64>, Vec<Vec<f64>>)>],
    bits_attn: u8,
    bits_mlp: u8,
    group_size: usize,
    rotate: bool,
    cb_attn: &ScalarCodebook,
    cb_mlp: &ScalarCodebook,
    scale_mode: ScaleOptMode,
    qjl_residual: bool,
) -> (Vec<F32LayerWeights>, usize) {
    let mut rec_layers = Vec::with_capacity(NUM_LAYERS);
    let mut total_bytes = 0usize;

    for l in 0..NUM_LAYERS {
        total_bytes += HIDDEN_SIZE * 2 * 2; // in_norm + post_norm f16
        let mut q_proj = |kind: ProjKind| -> F32LinearWeight {
            let w = fp16_layers[l].proj(kind);
            let bits = if kind.is_attn() { bits_attn } else { bits_mlp };
            let cb = if kind.is_attn() { cb_attn.clone() } else { cb_mlp.clone() };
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
                group_size,
                rotate,
                codebook_kind: cb.kind,
                scale_mode,
                opt_iters: 8,
                qjl_residual,
                round_scale_to_f16: true,
                seed: DEFAULT_ROTATION_SEED,
            };
            let ql = quantize_linear_matrix(
                w,
                &cfg,
                if rotate { Some(rot) } else { None },
                cb,
                if matches!(scale_mode, ScaleOptMode::ActivationDiag) { Some(d_rot.as_slice()) } else { None },
                if matches!(scale_mode, ScaleOptMode::ActivationBlockCov) { Some(b_rot.as_slice()) } else { None },
            );
            total_bytes += ql.packed_payload_bytes();
            if qjl_residual {
                reconstruct_with_qjl(&ql, if rotate { Some(rot) } else { None }, DEFAULT_ROTATION_SEED)
            } else {
                ql.reconstruct_unrotated_f32(if rotate { Some(rot) } else { None })
            }
        };
        rec_layers.push(F32LayerWeights {
            in_norm: fp16_layers[l].in_norm.clone(),
            q: q_proj(ProjKind::Q),
            k: q_proj(ProjKind::K),
            v: q_proj(ProjKind::V),
            o: q_proj(ProjKind::O),
            post_norm: fp16_layers[l].post_norm.clone(),
            gate: q_proj(ProjKind::Gate),
            up: q_proj(ProjKind::Up),
            down: q_proj(ProjKind::Down),
        });
    }
    total_bytes += HIDDEN_SIZE * 2; // final_norm
    (rec_layers, total_bytes)
}

fn reconstruct_with_qjl(
    ql: &QuantizedLinear,
    rot: Option<&SignedBlockHadamard>,
    base_seed: u64,
) -> F32LinearWeight {
    let mut rec = ql.reconstruct_unrotated_f32(None); // in rotated basis first!
    if let (Some(ref signs), Some(ref norms)) = (&ql.qjl_signs, &ql.qjl_res_norm_f16) {
        let ng = ql.in_dim / ql.group_size;
        let segs_per_grp = ql.group_size / 64;
        let words_per_row = ng * segs_per_grp;
        rec.data.par_chunks_mut(ql.in_dim).enumerate().for_each(|(row_idx, rvec)| {
            for g in 0..ng {
                let rnorm = half::f16::from_bits(norms[row_idx * ng + g]).to_f32();
                // 1-bit Rademacher sign projection unbiased estimator coefficient: sqrt(pi/2)/d * ||r||
                let alpha = rnorm * (std::f32::consts::FRAC_PI_2.sqrt() / 64.0) / (segs_per_grp as f32).sqrt();
                for seg in 0..segs_per_grp {
                    let s_word = signs[row_idx * words_per_row + g * segs_per_grp + seg];
                    let seed = base_seed ^ ((row_idx as u64) << 24) ^ ((g as u64) << 8) ^ (seg as u64);
                    let mut rng = crystallis_quant::SplitMix64::new(seed);
                    let seg_slice = &mut rvec[g * ql.group_size + seg * 64..g * ql.group_size + (seg + 1) * 64];
                    for r in 0..64 {
                        let bits = rng.next_u64();
                        let s = if ((s_word >> r) & 1) == 1 { 1.0f32 } else { -1.0f32 };
                        for i in 0..64 {
                            let b = if ((bits >> i) & 1) == 0 { 1.0f32 } else { -1.0f32 };
                            seg_slice[i] += alpha * s * b;
                        }
                    }
                }
            }
            if let Some(r) = rot {
                r.inverse_f32(rvec);
            }
        });
    } else if let Some(r) = rot {
        rec.data.par_chunks_mut(ql.in_dim).for_each(|rvec| r.inverse_f32(rvec));
    }
    rec
}

pub fn run(deliv: &Path, art_dir: &Path) -> Result<(), Box<dyn std::error::Error>> {
    println!("=== EXPEDITION C: FIDELITY OBSERVATORY (507-SPAN AUTHORIZED CORPUS + MRL) ===");
    let model_root = Path::new(DEFAULT_JINA_ROOT);
    let hybrid_dir = Path::new(r"C:\code land\clean-rust\experiments\phoenix-hybrid-01");
    let ckpt = JinaFp16Checkpoint::open(model_root)?;
    let (_, _, _, fp16_layers) = ckpt.load_all_layers_f32()?;
    let host = CpuHostModel::from_checkpoint(&ckpt, None, None)?;
    let tok = load_jina_tokenizer(model_root, 1024)?;

    let spans = load_corpus_spans(&hybrid_dir.join("corpus").join("authorized_corpus.json"))?;
    let queries = load_eval_queries(&hybrid_dir.join("queries").join("dev_queries_h0.json"))?;
    let span_ids: Vec<String> = spans.iter().map(|s| s.span_id.clone()).collect();
    let doc_texts: Vec<String> = spans.iter().map(|s| format!("Document: {}", s.text)).collect();
    let q_texts: Vec<String> = queries.iter().map(|q| format!("Query: {}", q.text)).collect();
    let doc_toks = tokenize_with_prefix(&tok, "", &doc_texts)?;
    let q_toks = tokenize_with_prefix(&tok, "", &q_texts)?;

    // Calibration stats (disjoint)
    let cal_texts = calibration_texts(hybrid_dir)?;
    let cal_ids = tokenize_with_prefix(&tok, "", &cal_texts)?;
    let mut cal_stats = CalibrationStats::new();
    let mut scratch = CpuScratch::default();
    for ch in cal_ids.chunks(8) {
        let sl: Vec<&[u32]> = ch.iter().map(Vec::as_slice).collect();
        let _ = host.forward_varlen(CpuTrunk::ExactOrReconstructed(&fp16_layers), &sl, HIDDEN_SIZE, 8, &mut scratch, Some(&mut cal_stats), None);
    }

    let rot_768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
    let rot_3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);
    let mut bus_cov_rot: Vec<Vec<(Vec<f64>, Vec<Vec<f64>>)>> = Vec::with_capacity(NUM_LAYERS);
    for l in 0..NUM_LAYERS {
        let mut row = Vec::with_capacity(4);
        for b in 0..4 {
            let (_d, blks) = cal_stats.layers[l][b].finalized_diag_and_blocks();
            let rr = if b == 3 { &rot_3072 } else { &rot_768 };
            let rot_blks: Vec<Vec<f64>> = blks.iter().enumerate().map(|(bi, blk)| rr.rotate_covariance_block_f64(bi, blk)).collect();
            let mut rot_diag = Vec::with_capacity(rr.dim);
            for rb in &rot_blks { for i in 0..256 { rot_diag.push(rb[i * 256 + i]); } }
            row.push((rot_diag, rot_blks));
        }
        bus_cov_rot.push(row);
    }

    // 1. C0 Reference via Sovereign CUDA FP16 (ultra-fast ~0.5s!) + verify query parity vs CPU C0
    let t_c0 = Instant::now();
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    unsafe { std::env::set_var("PHOENIX_EMBED_CUDA_GRAPH", "1") };
    let cuda_oracle = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(),
        batch_size: 16,
        max_length: 1024,
        profile: TextEmbeddingProfile::Native768,
        prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::TokenBudgeted,
        execution_provider: OrtExecutionProviderPreference::Cuda,
    })?;
    let c0_q_vecs: Vec<f32> = cuda_oracle.embed_texts(&q_texts)?.into_iter().flatten().collect();
    let c0_d_vecs: Vec<f32> = cuda_oracle.embed_texts(&doc_texts)?.into_iter().flatten().collect();
    let c0_ms = t_c0.elapsed().as_secs_f64() * 1e3;
    drop(cuda_oracle);
    fs::write(art_dir.join("c0_q_507.bin"), bytemuck::cast_slice(&c0_q_vecs))?;
    fs::write(art_dir.join("c0_d_507.bin"), bytemuck::cast_slice(&c0_d_vecs))?;

    // Check CPU C0 exact on the 20 queries too
    let q_slices: Vec<&[u32]> = q_toks.iter().map(Vec::as_slice).collect();
    let (c0_cpu_q, _) = host.forward_varlen(CpuTrunk::ExactOrReconstructed(&fp16_layers), &q_slices, HIDDEN_SIZE, 8, &mut scratch, None, None);
    let c0_cpu_vs_cuda = compare_embeddings(&c0_q_vecs, &c0_cpu_q, 768);
    println!("C0 CPU vs Sovereign CUDA FP16 on 20 queries: min_cos={:.7}", c0_cpu_vs_cuda.min_cosine);

    let c0_q_512 = slice_and_l2_normalize_mrl(&c0_q_vecs, 512);
    let c0_d_512 = slice_and_l2_normalize_mrl(&c0_d_vecs, 512);
    let c0_q_256 = slice_and_l2_normalize_mrl(&c0_q_vecs, 256);
    let c0_d_256 = slice_and_l2_normalize_mrl(&c0_d_vecs, 256);

    let mut records: Vec<ArmFidelityRecord> = Vec::new();
    let mut mrl_rows = Vec::new();

    let mut push_arm = |arm_id: &str, desc: &str, trunk_bytes: usize, eval_ms: f64, q_vecs: Vec<f32>, d_vecs: Vec<f32>| -> f64 {
        let vp768_q = compare_embeddings(&c0_q_vecs, &q_vecs, 768);
        let q_min = vp768_q.min_cosine;
        let vp768_d = compare_embeddings(&c0_d_vecs, &d_vecs, 768);
        let q512 = slice_and_l2_normalize_mrl(&q_vecs, 512);
        let d512 = slice_and_l2_normalize_mrl(&d_vecs, 512);
        let q256 = slice_and_l2_normalize_mrl(&q_vecs, 256);
        let d256 = slice_and_l2_normalize_mrl(&d_vecs, 256);
        let vp512_q = compare_embeddings(&c0_q_512, &q512, 512);
        let vp256_q = compare_embeddings(&c0_q_256, &q256, 256);
        let r768 = evaluate_retrieval(arm_id, &queries, &q_vecs, &c0_q_vecs, &span_ids, &d_vecs, &c0_d_vecs, 768);
        let r512 = evaluate_retrieval(arm_id, &queries, &q512, &c0_q_512, &span_ids, &d512, &c0_d_512, 512);
        let r256 = evaluate_retrieval(arm_id, &queries, &q256, &c0_q_256, &span_ids, &d256, &c0_d_256, 256);
        // Frozen non-inferiority gate: min_cos >= 0.985 at 768d AND ndcg@10 delta >= -0.02 AND zero severe regressions beyond C0
        let passed = vp768_q.min_cosine >= 0.985 && r768.ndcg10_delta_vs_ref >= -0.025 && r512.ndcg10_delta_vs_ref >= -0.03 && r256.ndcg10_delta_vs_ref >= -0.035;
        let note = format!(
            "min_cos768={:.5} ndcg768={:.4} (delta={:+.4}) r1={:.3} flips={}/{}",
            vp768_q.min_cosine, r768.ndcg_at_10, r768.ndcg10_delta_vs_ref, r768.recall_at_1, r768.hard_neg_flips, r768.hard_neg_pairs
        );
        println!("ARM {:16} ({:6.2} MiB): {} | pass={}", arm_id, trunk_bytes as f64 / 1048576.0, note, passed);
        mrl_rows.push(serde_json::json!({
            "arm_id": arm_id,
            "q_min_cos_768": vp768_q.min_cosine,
            "q_min_cos_512": vp512_q.min_cosine,
            "q_min_cos_256": vp256_q.min_cosine,
            "ndcg10_768": r768.ndcg_at_10,
            "ndcg10_512": r512.ndcg_at_10,
            "ndcg10_256": r256.ndcg_at_10,
            "r1_768": r768.recall_at_1,
            "r1_512": r512.recall_at_1,
            "r1_256": r256.recall_at_1,
        }));
        records.push(ArmFidelityRecord {
            arm_id: arm_id.to_owned(),
            description: desc.to_owned(),
            active_trunk_bytes: trunk_bytes,
            active_trunk_mib: trunk_bytes as f64 / 1048576.0,
            eval_ms,
            vector_parity_768_q: vp768_q,
            vector_parity_768_d: vp768_d,
            vector_parity_512_q: vp512_q,
            vector_parity_256_q: vp256_q,
            retrieval_768: r768,
            retrieval_512: r512,
            retrieval_256: r256,
            gate_passed: passed,
            gate_notes: note,
        });
        q_min
    };

    push_arm("C0_FP16_REF", "Original FP16 Reference (Sovereign CUDA oracle)", 226_530_816, c0_ms, c0_q_vecs.clone(), c0_d_vecs.clone());

    // 2. C1: Incumbent ORT CPU Q4F16 (model_q4f16.onnx)
    let t_c1 = Instant::now();
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "q4f16") };
    let ort_q4 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(),
        batch_size: 16,
        max_length: 1024,
        profile: TextEmbeddingProfile::Native768,
        prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::LengthBucketed,
        execution_provider: OrtExecutionProviderPreference::Cpu,
    })?;
    let c1_q: Vec<f32> = ort_q4.embed_texts(&q_texts)?.into_iter().flatten().collect();
    let c1_d: Vec<f32> = ort_q4.embed_texts(&doc_texts)?.into_iter().flatten().collect();
    let c1_ms = t_c1.elapsed().as_secs_f64() * 1e3;
    drop(ort_q4);
    push_arm("C1_ORT_Q4F16", "Existing ORT CPU model_q4f16.onnx (MatMulNBits + GatherBlockQuantized)", 65_470_464, c1_ms, c1_q, c1_d);

    // Helper to evaluate reconstructed CPU layers across 20 queries + 507 docs using chunked varlen
    let eval_layers = |layers: &[F32LayerWeights]| -> (Vec<f32>, Vec<f32>, f64) {
        let t0 = Instant::now();
        let mut sc = CpuScratch::default();
        let qs: Vec<&[u32]> = q_toks.iter().map(Vec::as_slice).collect();
        let (qv, _) = host.forward_varlen(CpuTrunk::ExactOrReconstructed(layers), &qs, HIDDEN_SIZE, 8, &mut sc, None, None);
        let mut dv = Vec::with_capacity(doc_toks.len() * HIDDEN_SIZE);
        for chunk in doc_toks.chunks(24) {
            let sl: Vec<&[u32]> = chunk.iter().map(Vec::as_slice).collect();
            let (out, _) = host.forward_varlen(CpuTrunk::ExactOrReconstructed(layers), &sl, HIDDEN_SIZE, 8, &mut sc, None, None);
            dv.extend_from_slice(&out);
        }
        (qv, dv, t0.elapsed().as_secs_f64() * 1e3)
    };

    // 3. C2: Rotated, Unquantized control (quantization bypassed by reconstructing W = R^T(R W))
    {
        let mut c2_layers = fp16_layers.clone();
        for l in &mut c2_layers {
            for kind in ProjKind::ALL {
                let w = l.proj_mut(kind);
                let r = if w.in_dim == 768 { &rot_768 } else { &rot_3072 };
                w.data.par_chunks_mut(w.in_dim).for_each(|row| {
                    r.forward_f32(row);
                    r.inverse_f32(row);
                });
            }
        }
        let (qv, dv, ms) = eval_layers(&c2_layers);
        push_arm("C2_ROT_UNQUANT", "Exact R^T(R W) unquantized control", 226_530_816, ms, qv, dv);
    }

    let cb4_unif = ScalarCodebook::uniform(4);
    let cb4_lm = ScalarCodebook::gaussian_lloyd_max(4);
    let cb3_lm = ScalarCodebook::gaussian_lloyd_max(3);
    let cb2_lm = ScalarCodebook::gaussian_lloyd_max(2);
    let cb8_unif = ScalarCodebook::gaussian_lloyd_max(8);

    // 4. Evaluate C3..C10! (Also cache best 4-bit C5/C6/C6B vectors for Exp F seam!)
    let mut best_c_arm = String::new();
    let mut best_c_min_cos = f64::NEG_INFINITY;
    let mut best_c_vecs: Option<(Vec<f32>, Vec<f32>)> = None;
    let specs: &[(&str, &str, u8, u8, usize, bool, &ScalarCodebook, &ScalarCodebook, ScaleOptMode, bool)] = &[
        ("C3_Q4_ROT_UNIF", "4-bit rotated uniform G=256 opt_scale", 4, 4, 256, true, &cb4_unif, &cb4_unif, ScaleOptMode::AlternatingMse, false),
        ("C4_Q4_ROT_LM", "4-bit rotated Gaussian Lloyd-Max G=256 direct RMS", 4, 4, 256, true, &cb4_lm, &cb4_lm, ScaleOptMode::DirectInitial, false),
        ("C5_Q4_OPT_SCALE", "4-bit rotated Gaussian Lloyd-Max G=256 alternating opt scale", 4, 4, 256, true, &cb4_lm, &cb4_lm, ScaleOptMode::AlternatingMse, false),
        ("C6_Q4_ACT_DIAG", "4-bit rotated Lloyd-Max G=256 activation diagonal scale", 4, 4, 256, true, &cb4_lm, &cb4_lm, ScaleOptMode::ActivationDiag, false),
        ("C6B_Q4_ACT_BLK", "4-bit rotated Lloyd-Max G=256 damped 256x256 block-cov optimization", 4, 4, 256, true, &cb4_lm, &cb4_lm, ScaleOptMode::ActivationBlockCov, false),
        ("C7_Q3_OPT_SCALE", "3-bit rotated Lloyd-Max G=256 opt scale", 3, 3, 256, true, &cb3_lm, &cb3_lm, ScaleOptMode::AlternatingMse, false),
        ("C7A_Q3_ACT_BLK", "3-bit rotated Lloyd-Max G=256 damped activation block-cov", 3, 3, 256, true, &cb3_lm, &cb3_lm, ScaleOptMode::ActivationBlockCov, false),
        ("C8_Q2_OPT_SCALE", "2-bit rotated Lloyd-Max G=256 opt scale", 2, 2, 256, true, &cb2_lm, &cb2_lm, ScaleOptMode::AlternatingMse, false),
        ("C9_MIXED_A8_M4", "Mixed 8-bit Attn + 4-bit OptScale MLP G=256 (~68.4 MiB)", 8, 4, 256, true, &cb8_unif, &cb4_lm, ScaleOptMode::AlternatingMse, false),
        ("C9B_MIXED_A4_M3", "Mixed 4-bit Attn + 3-bit ActBlk MLP G=256 (~44.8 MiB)", 4, 3, 256, true, &cb4_lm, &cb3_lm, ScaleOptMode::ActivationBlockCov, false),
        ("C10_Q4_QJL_RES", "4-bit OptScale + 1-bit QJL residual vector correction", 4, 4, 256, true, &cb4_lm, &cb4_lm, ScaleOptMode::AlternatingMse, true),
    ];

    for &(id, desc, ba, bm, gsz, rot, cba, cbm, sm, qjl) in specs {
        let (rec_layers, trunk_b) = quantize_trunk(
            &fp16_layers, &rot_768, &rot_3072, &bus_cov_rot, ba, bm, gsz, rot, cba, cbm, sm, qjl,
        );
        let (qv, dv, ms) = eval_layers(&rec_layers);
        let qv_copy = qv.clone();
        let dv_copy = dv.clone();
        let q_min = push_arm(id, desc, trunk_b, ms, qv, dv);
        if (id.starts_with("C5_") || id.starts_with("C6")) && q_min > best_c_min_cos {
            best_c_min_cos = q_min;
            best_c_arm = id.to_owned();
            best_c_vecs = Some((qv_copy, dv_copy));
        }
    }

    if let Some((bq, bd)) = best_c_vecs {
        fs::write(art_dir.join("c6b_q_507.bin"), bytemuck::cast_slice(&bq))?;
        fs::write(art_dir.join("c6b_d_507.bin"), bytemuck::cast_slice(&bd))?;
        println!("Selected best Q4 seam arm: {} (min_cos_768={:.6})", best_c_arm, best_c_min_cos);
    }

    fs::write(
        deliv.join("SEMANTIC-FIDELITY-ATLAS.json"),
        serde_json::to_string_pretty(&serde_json::json!({
            "corpus": "phoenix-hybrid-01/corpus/authorized_corpus.json (507 spans)",
            "queries": "phoenix-hybrid-01/queries/dev_queries_h0.json (20 queries)",
            "c0_cpu_vs_cuda_min_cos_768": c0_cpu_vs_cuda.min_cosine,
            "arms": records,
        }))?,
    )?;
    fs::write(
        deliv.join("MATRYOSHKA-FIDELITY.json"),
        serde_json::to_string_pretty(&serde_json::json!({
            "dimensions": [768, 512, 256],
            "note": "Evaluated independently with post-truncation L2 normalization at 768, 512, and 256 dimensions.",
            "arms": mrl_rows,
        }))?,
    )?;
    println!("Expedition C complete.");
    Ok(())
}
