use std::collections::BTreeMap;
use std::fs;
use std::path::Path;
use std::process::Command;

use crystallis_core::{
    current_process_memory, file_blake3_and_size, parse_onnx_initializers, JinaFp16Checkpoint,
    ProjKind, DEFAULT_JINA_ROOT, HIDDEN_SIZE, INTERMEDIATE_SIZE, NUM_LAYERS,
};
use crystallis_cpu::{CalibrationStats, CpuHostModel, CpuScratch, CpuTrunk};
use crystallis_engine::{
    compare_embeddings, load_corpus_spans, load_eval_queries, load_jina_tokenizer,
    slice_and_l2_normalize_mrl, tokenize_with_prefix,
};
use crystallis_quant::{
    distribution_stats, quantize_linear_matrix, QuantConfig, ScalarCodebook,
    ScaleOptMode, SignedBlockHadamard, ALT_ROTATION_SEED_1, DEFAULT_ROTATION_SEED,
};
use phoenix_embed::{
    EmbeddingBatchOrder, OrtExecutionProviderPreference, OrtTextEmbedConfig, OrtTextEmbedder,
    TextEmbeddingInputPrefix, TextEmbeddingPooling, TextEmbeddingProfile,
};
use serde::Serialize;

#[derive(Serialize)]
struct CustodyEntry {
    rel_path: String,
    bytes: u64,
    blake3: String,
    sha256: Option<String>,
}

pub fn sha256_powershell(path: &Path) -> String {
    let out = Command::new("powershell")
        .args([
            "-NoProfile",
            "-Command",
            &format!("(Get-FileHash -Algorithm SHA256 -LiteralPath '{}').Hash.ToLower()", path.display()),
        ])
        .output();
    if let Ok(o) = out {
        if o.status.success() {
            return String::from_utf8_lossy(&o.stdout).trim().to_owned();
        }
    }
    String::new()
}

pub fn calibration_texts(model_corpus_dir: &Path) -> Result<Vec<String>, Box<dyn std::error::Error>> {
    // Strictly disjoint calibration corpus from held-out H0 & H0-Scale eval sets:
    // 1. Calibration dev probes from dev_probes_h1_c3_calibration.json (16 texts)
    // 2. phoenix-jina-bench corpus texts + H0-Scale non-judged spans not referenced by H0/H0-Scale/B3/P3 queries
    let mut texts = Vec::new();
    let probes_path = model_corpus_dir.join("queries").join("dev_probes_h1_c3_calibration.json");
    let raw = fs::read_to_string(&probes_path)?;
    let val: serde_json::Value = serde_json::from_str(&raw)?;
    if let Some(arr) = val["probes"].as_array() {
        for p in arr {
            if let Some(t) = p["text"].as_str() {
                texts.push(format!("Query: {t}"));
            }
        }
    }
    // Add disjoint spans from h0_scale_corpus (skipping any ID referenced in query files)
    let mut excluded_ids = std::collections::HashSet::new();
    for qfn in ["dev_queries_h0.json", "dev_queries_h0_scale.json", "dev_queries_b3_fresh_dev.json", "dev_queries_p3_fresh_dev.json"] {
        if let Ok(qs) = load_eval_queries(&model_corpus_dir.join("queries").join(qfn)) {
            for q in qs {
                for id in q.relevant_span_ids { excluded_ids.insert(id); }
                for id in q.superseded_span_ids { excluded_ids.insert(id); }
                for id in q.superseded_or_wrong_version_span_ids { excluded_ids.insert(id); }
            }
        }
    }
    let h0_scale = load_corpus_spans(&model_corpus_dir.join("corpus").join("h0_scale_corpus.json"))?;
    for sp in h0_scale.iter().step_by(43) {
        if !excluded_ids.contains(&sp.span_id) && texts.len() < 64 {
            texts.push(format!("Document: {}", sp.text));
        }
    }
    Ok(texts)
}

pub fn run(deliv: &Path, art_dir: &Path) -> Result<(), Box<dyn std::error::Error>> {
    println!("=== EXPEDITION A: MODEL CUSTODY, ANATOMY & EXACT BASELINE PARITY ===");
    let model_root = Path::new(DEFAULT_JINA_ROOT);
    let ckpt = JinaFp16Checkpoint::open(model_root)?;

    // 1. Custody manifest
    let mut file_entries = Vec::new();
    for rel in [
        "config.json",
        "tokenizer.json",
        "tokenizer_config.json",
        "onnx/model.onnx",
        "onnx/model_fp16.onnx",
        "onnx/model_fp16.onnx_data",
        "onnx/model_q4f16.onnx",
        "onnx/model_q4f16.onnx_data",
        "onnx/model_quantized.onnx",
        "onnx/model_quantized.onnx_data",
    ] {
        let p = model_root.join(rel);
        let (bytes, blake3) = file_blake3_and_size(&p)?;
        let sha256 = sha256_powershell(&p);
        file_entries.push(CustodyEntry {
            rel_path: rel.to_owned(),
            bytes,
            blake3,
            sha256: if sha256.is_empty() { None } else { Some(sha256) },
        });
    }
    let git_head = Command::new("git")
        .args(["-C", r"C:\code land\clean-rust", "rev-parse", "HEAD"])
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned())
        .unwrap_or_default();

    let custody = serde_json::json!({
        "campaign": "crystallis-c00-representation-native-encoder-v01",
        "qualification": "HOLD",
        "model_repo_reference": "jinaai/jina-embeddings-v5-text-nano-retrieval",
        "local_model_root": DEFAULT_JINA_ROOT,
        "upstream_license_note": "CC BY-NC 4.0 (verify before any future commercial deployment)",
        "source_repo_root": r"C:\code land\clean-rust",
        "source_git_head": git_head,
        "parameter_anatomy": &ckpt.anatomy,
        "local_model_assets": file_entries,
        "local_onnx_completeness_note": "onnx/model.onnx is graph-only (external model.onnx_data absent locally); model_fp16.onnx+data, model_q4f16.onnx+data, and model_quantized.onnx+data are complete.",
    });
    fs::write(deliv.join("CUSTODY-MANIFEST.json"), serde_json::to_string_pretty(&custody)?)?;

    // 2. Tensor manifest across fp16, q4f16, quantized
    let fp16_inits = parse_onnx_initializers(&model_root.join("onnx/model_fp16.onnx"))?;
    let q4_inits = parse_onnx_initializers(&model_root.join("onnx/model_q4f16.onnx"))?;
    let q8_inits = parse_onnx_initializers(&model_root.join("onnx/model_quantized.onnx"))?;
    let tensor_manifest = serde_json::json!({
        "fp16_initializer_count": fp16_inits.len(),
        "fp16_tensors": fp16_inits,
        "q4f16_initializer_count": q4_inits.len(),
        "q4f16_embed_bytes": q4_inits.iter().filter(|t| t.name.contains("embed_tokens")).map(|t| t.length).sum::<usize>(),
        "q4f16_dense_trunk_bytes": q4_inits.iter().filter(|t| t.location.is_some() && !t.name.contains("embed_tokens") && !t.name.contains("layernorm") && t.name != "cos_cache" && t.name != "sin_cache").map(|t| t.length).sum::<usize>(),
        "q8_initializer_count": q8_inits.len(),
        "q8_embed_bytes": q8_inits.iter().filter(|t| t.name.contains("embed_tokens")).map(|t| t.length).sum::<usize>(),
        "q8_dense_trunk_bytes": q8_inits.iter().filter(|t| t.location.is_some() && !t.name.contains("embed_tokens") && !t.name.contains("layernorm") && t.name != "cos_cache" && t.name != "sin_cache").map(|t| t.length).sum::<usize>(),
    });
    fs::write(deliv.join("TENSOR-MANIFEST.json"), serde_json::to_string_pretty(&tensor_manifest)?)?;

    // 3. Load CPU Reference & Verify Exact C0 vs ORT CPU FP16 Oracle at 768 / 512 / 256 MRL!
    let (_cos, _sin, _fin, fp16_layers) = ckpt.load_all_layers_f32()?;
    let host = CpuHostModel::from_checkpoint(&ckpt, None, None)?;
    let tok = load_jina_tokenizer(model_root, 1024)?;

    let probe_inputs = vec![
        "Query: how does the refuge tear open and threaten the characters?".to_owned(),
        "Query: how are Matryoshka representations truncated and normalized cleanly?".to_owned(),
        "Document: The refuge tore open while the room lost its certainty.".to_owned(),
        "Document: Kai and Aella braced as the hidden structure began to fail under archival verification.".to_owned(),
    ];
    let probe_ids = tokenize_with_prefix(&tok, "", &probe_inputs)?;
    let probe_slices: Vec<&[u32]> = probe_ids.iter().map(Vec::as_slice).collect();
    let mut scratch = CpuScratch::default();
    let (c0_full, _) = host.forward_varlen(
        CpuTrunk::ExactOrReconstructed(&fp16_layers),
        &probe_slices,
        HIDDEN_SIZE,
        8,
        &mut scratch,
        None,
        None,
    );

    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "fp16") };
    let ort_fp16 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(),
        batch_size: 8,
        max_length: 1024,
        profile: TextEmbeddingProfile::Native768,
        prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::LengthBucketed,
        execution_provider: OrtExecutionProviderPreference::Cpu,
    })?;
    let mem_after_ort_fp16 = current_process_memory()?;
    let ort_full = ort_fp16.embed_texts(&probe_inputs)?.into_iter().flatten().collect::<Vec<_>>();
    drop(ort_fp16);

    let parity_768 = compare_embeddings(&ort_full, &c0_full, 768);
    let parity_512 = compare_embeddings(
        &slice_and_l2_normalize_mrl(&ort_full, 512),
        &slice_and_l2_normalize_mrl(&c0_full, 512),
        512,
    );
    let parity_256 = compare_embeddings(
        &slice_and_l2_normalize_mrl(&ort_full, 256),
        &slice_and_l2_normalize_mrl(&c0_full, 256),
        256,
    );
    println!(
        "C0 vs ORT CPU FP16 min_cos: 768d={:.7}, 512d={:.7}, 256d={:.7}",
        parity_768.min_cosine, parity_512.min_cosine, parity_256.min_cosine
    );
    assert!(parity_768.min_cosine >= 0.99999, "C0 parity check failed!");

    // Check ORT CPU Q4F16 baseline parity vs ORT FP16 too
    unsafe { std::env::set_var("PHOENIX_EMBED_MODEL_VARIANT", "q4f16") };
    let ort_q4 = OrtTextEmbedder::load(&OrtTextEmbedConfig {
        model_root: model_root.to_path_buf(),
        batch_size: 8,
        max_length: 1024,
        profile: TextEmbeddingProfile::Native768,
        prefix_passage: false,
        pooling: TextEmbeddingPooling::LastToken,
        input_prefix: TextEmbeddingInputPrefix::None,
        batch_order: EmbeddingBatchOrder::LengthBucketed,
        execution_provider: OrtExecutionProviderPreference::Cpu,
    })?;
    let mem_after_ort_q4 = current_process_memory()?;
    let ort_q4_full = ort_q4.embed_texts(&probe_inputs)?.into_iter().flatten().collect::<Vec<_>>();
    drop(ort_q4);
    let q4_vs_fp16 = compare_embeddings(&ort_full, &ort_q4_full, 768);
    println!("ORT Q4F16 vs FP16 min_cos={:.7} mean_cos={:.7}", q4_vs_fp16.min_cosine, q4_vs_fp16.mean_cosine);

    // Save C0 oracle parity check
    let parity_exp_a = serde_json::json!({
        "c0_rust_vs_ort_fp16_768": parity_768,
        "c0_rust_vs_ort_fp16_512": parity_512,
        "c0_rust_vs_ort_fp16_256": parity_256,
        "ort_q4f16_vs_ort_fp16_768": q4_vs_fp16,
        "host_mem_with_ort_fp16": mem_after_ort_fp16,
        "host_mem_with_ort_q4f16": mem_after_ort_q4,
    });
    fs::write(art_dir.join("exp_a_parity.json"), serde_json::to_string_pretty(&parity_exp_a)?)?;

    // === EXPEDITION B: MATHEMATICAL OBSERVATORY & REAL WEIGHT/ACTIVATION ATLAS ===
    println!("\n=== EXPEDITION B: COLLECTING CALIBRATION ACTIVATIONS & WEIGHT ATLAS ===");
    let hybrid_dir = Path::new(r"C:\code land\clean-rust\experiments\phoenix-hybrid-01");
    let cal_texts = calibration_texts(hybrid_dir)?;
    let cal_ids = tokenize_with_prefix(&tok, "", &cal_texts)?;
    let mut cal_stats = CalibrationStats::new();
    for chunk in cal_ids.chunks(8) {
        let slices: Vec<&[u32]> = chunk.iter().map(Vec::as_slice).collect();
        let _ = host.forward_varlen(
            CpuTrunk::ExactOrReconstructed(&fp16_layers),
            &slices,
            HIDDEN_SIZE,
            8,
            &mut scratch,
            Some(&mut cal_stats),
            None,
        );
    }
    println!("Collected exact activations over {} calibration sequences.", cal_texts.len());

    // Precompute rotated block covariances for block_size=256 (seed = DEFAULT)
    let rot_768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
    let rot_3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);
    let rot_768_s1 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, ALT_ROTATION_SEED_1);
    let rot_3072_s1 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, ALT_ROTATION_SEED_1);

    // Precompute finalized Sigma_rot for each (layer, bus 0..4)
    let mut bus_cov_rot: Vec<[(Vec<f64>, Vec<Vec<f64>>); 4]> = Vec::with_capacity(NUM_LAYERS);
    let mut act_summary = Vec::new();
    for l in 0..NUM_LAYERS {
        let mut arr: [(Vec<f64>, Vec<Vec<f64>>); 4] = Default::default();
        for b in 0..4 {
            let (raw_diag, raw_blks) = cal_stats.layers[l][b].finalized_diag_and_blocks();
            let rot_ref = if b == 3 { &rot_3072 } else { &rot_768 };
            let rot_blks: Vec<Vec<f64>> = raw_blks
                .iter()
                .enumerate()
                .map(|(bi, blk)| rot_ref.rotate_covariance_block_f64(bi, blk))
                .collect();
            let mut rot_diag = Vec::with_capacity(rot_ref.dim);
            for rb in &rot_blks {
                for i in 0..256 {
                    rot_diag.push(rb[i * 256 + i]);
                }
            }
            let raw_max = raw_diag.iter().copied().fold(0.0f64, f64::max);
            let raw_min = raw_diag.iter().copied().fold(f64::MAX, f64::min);
            let raw_mean = raw_diag.iter().sum::<f64>() / raw_diag.len() as f64;
            let rot_max = rot_diag.iter().copied().fold(0.0f64, f64::max);
            let rot_min = rot_diag.iter().copied().fold(f64::MAX, f64::min);
            act_summary.push(serde_json::json!({
                "layer": l,
                "bus": b,
                "tokens": cal_stats.layers[l][b].samples,
                "raw_diag_min": raw_min,
                "raw_diag_mean": raw_mean,
                "raw_diag_max": raw_max,
                "raw_anisotropy_ratio": raw_max / raw_min.max(1e-12),
                "rot_diag_min": rot_min,
                "rot_diag_max": rot_max,
                "rot_anisotropy_ratio": rot_max / rot_min.max(1e-12),
            }));
            arr[b] = (rot_diag, rot_blks);
        }
        bus_cov_rot.push(arr);
    }
    fs::write(
        deliv.join("ACTIVATION-COVARIANCE-ATLAS.json"),
        serde_json::to_string_pretty(&serde_json::json!({
            "calibration_sequences": cal_texts.len(),
            "note": "Diagonal second-moment and 256x256 block-covariance before vs after H256 randomized Hadamard transform.",
            "buses": act_summary,
        }))?,
    )?;

    // Fit empirical Lloyd-Max codebooks from rotated sample weights across all layers (sample 1/32 rows)
    let mut sample_rot_coords = Vec::with_capacity(500_000);
    for l in 0..NUM_LAYERS {
        for &kind in &ProjKind::ALL {
            let w = fp16_layers[l].proj(kind);
            let r = if w.in_dim == 768 { &rot_768 } else { &rot_3072 };
            for row in w.data.chunks_exact(w.in_dim).step_by(32) {
                let mut tmp = row.to_vec();
                r.forward_f32(&mut tmp);
                for grp in tmp.chunks_exact(256) {
                    let rms = (grp.iter().map(|&v| f64::from(v) * f64::from(v)).sum::<f64>() / 256.0)
                        .sqrt()
                        .max(1e-12) as f32;
                    for &v in grp {
                        sample_rot_coords.push(v / rms);
                    }
                }
            }
        }
    }
    let cb_gauss_4 = ScalarCodebook::gaussian_lloyd_max(4);
    let cb_gauss_3 = ScalarCodebook::gaussian_lloyd_max(3);
    let cb_gauss_2 = ScalarCodebook::gaussian_lloyd_max(2);
    let cb_emp_4 = ScalarCodebook::fit_empirical(4, &sample_rot_coords);
    let cb_emp_3 = ScalarCodebook::fit_empirical(3, &sample_rot_coords);
    let cb_emp_2 = ScalarCodebook::fit_empirical(2, &sample_rot_coords);
    let cb_unif_4 = ScalarCodebook::uniform(4);
    let _cb_unif_3 = ScalarCodebook::uniform(3);
    let _cb_unif_2 = ScalarCodebook::uniform(2);

    // Evaluate all 84 matrices across representative quantization configurations!
    let mut matrix_records = Vec::new();
    let mut sensitivity_rows = Vec::new();
    let mut agg_by_arm: BTreeMap<String, (f64, f64, usize)> = BTreeMap::new();

    for l in 0..NUM_LAYERS {
        for &kind in &ProjKind::ALL {
            let w = fp16_layers[l].proj(kind);
            let rot = if w.in_dim == 768 { &rot_768 } else { &rot_3072 };
            let rot_s1 = if w.in_dim == 768 { &rot_768_s1 } else { &rot_3072_s1 };
            let bus_idx = match kind {
                ProjKind::Q | ProjKind::K | ProjKind::V => 0,
                ProjKind::O => 1,
                ProjKind::Gate | ProjKind::Up => 2,
                ProjKind::Down => 3,
            };
            let (ref rot_diag, ref rot_blks) = bus_cov_rot[l][bus_idx];

            // Compute weight stats before/after rotation cleanly
            let (max_b, kurt_b) = distribution_stats(&w.data);
            let mut tmp_all = w.data.clone();
            for rrow in tmp_all.chunks_exact_mut(w.in_dim) {
                rot.forward_f32(rrow);
            }
            let (max_a, kurt_a) = distribution_stats(&tmp_all);

            let schemes = [
                ("unrot_unif_b4_g256", 4u8, 256usize, false, cb_unif_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("unrot_lm_b4_g256", 4, 256, false, cb_gauss_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_unif_b4_g256", 4, 256, true, cb_unif_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_gauss_direct_b4_g256", 4, 256, true, cb_gauss_4.clone(), ScaleOptMode::DirectInitial, DEFAULT_ROTATION_SEED),
                ("rot_gauss_opt_b4_g256", 4, 256, true, cb_gauss_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_emp_opt_b4_g256", 4, 256, true, cb_emp_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_actdiag_b4_g256", 4, 256, true, cb_gauss_4.clone(), ScaleOptMode::ActivationDiag, DEFAULT_ROTATION_SEED),
                ("rot_actblk_b4_g256", 4, 256, true, cb_gauss_4.clone(), ScaleOptMode::ActivationBlockCov, DEFAULT_ROTATION_SEED),
                ("rot_gauss_opt_b4_g128", 4, 128, true, cb_gauss_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_gauss_opt_b4_g64", 4, 64, true, cb_gauss_4.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_seed1_opt_b4_g256", 4, 256, true, cb_gauss_4.clone(), ScaleOptMode::AlternatingMse, ALT_ROTATION_SEED_1),
                ("rot_gauss_opt_b3_g256", 3, 256, true, cb_gauss_3.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_actdiag_b3_g256", 3, 256, true, cb_gauss_3.clone(), ScaleOptMode::ActivationDiag, DEFAULT_ROTATION_SEED),
                ("rot_gauss_opt_b2_g256", 2, 256, true, cb_gauss_2.clone(), ScaleOptMode::AlternatingMse, DEFAULT_ROTATION_SEED),
                ("rot_actdiag_b2_g256", 2, 256, true, cb_gauss_2.clone(), ScaleOptMode::ActivationDiag, DEFAULT_ROTATION_SEED),
            ];

            for (name, bits, gsz, is_rot, cb, sm, sd) in schemes {
                let r_opt = if !is_rot { None } else if sd == ALT_ROTATION_SEED_1 { Some(rot_s1) } else { Some(rot) };
                let cfg = QuantConfig {
                    bits,
                    group_size: gsz,
                    rotate: is_rot,
                    codebook_kind: cb.kind,
                    scale_mode: sm,
                    opt_iters: 8,
                    qjl_residual: false,
                    round_scale_to_f16: true,
                    seed: sd,
                };
                let q = quantize_linear_matrix(
                    w,
                    &cfg,
                    r_opt,
                    cb,
                    if matches!(sm, ScaleOptMode::ActivationDiag) { Some(rot_diag.as_slice()) } else { None },
                    if matches!(sm, ScaleOptMode::ActivationBlockCov) { Some(rot_blks.as_slice()) } else { None },
                );
                // Compute activation-weighted projection distortion tr(E Sigma_rot E^T) on 4-bit OptScale/ActDiag/ActBlk
                let mut proj_mse_num = 0.0f64;
                let mut proj_den = 0.0f64;
                if bits == 4 && gsz == 256 && is_rot && sd == DEFAULT_ROTATION_SEED && matches!(name, "rot_gauss_opt_b4_g256" | "rot_actdiag_b4_g256" | "rot_actblk_b4_g256") {
                    let mut dec = vec![0.0f32; w.in_dim];
                    let ng = w.in_dim / 256;
                    for row in (0..w.out_dim).step_by(8) {
                        q.decode_row_into(row, &mut dec);
                        let orig_r = &tmp_all[row * w.in_dim..(row + 1) * w.in_dim];
                        for g in 0..ng {
                            for i in 0..256 {
                                let idx = g * 256 + i;
                                let e = f64::from(dec[idx] - orig_r[idx]);
                                let o = f64::from(orig_r[idx]);
                                proj_mse_num += e * e * rot_diag[idx];
                                proj_den += o * o * rot_diag[idx];
                            }
                        }
                    }
                    sensitivity_rows.push(serde_json::json!({
                        "layer": l,
                        "proj": kind.label(),
                        "arm": name,
                        "weight_rel_mse": q.stats.relative_mse_final_f16_scale,
                        "proj_diag_rel_mse": proj_mse_num / proj_den.max(1e-30),
                    }));
                }

                let ent = agg_by_arm.entry(name.to_owned()).or_insert((0.0, 0.0, 0));
                ent.0 += q.stats.relative_mse_final_f16_scale;
                ent.1 += q.stats.relative_mse_initial;
                ent.2 += 1;

                if l == 0 || l == 6 || l == 11 {
                    matrix_records.push(serde_json::json!({
                        "layer": l,
                        "proj": kind.label(),
                        "arm": name,
                        "max_abs_before": max_b,
                        "max_abs_after_rot": max_a,
                        "kurtosis_before": kurt_b,
                        "kurtosis_after_rot": kurt_a,
                        "stats": q.stats,
                    }));
                }
            }
        }
    }

    println!("\nMean Weight Relative MSE across all 84 matrices:");
    let mut agg_summary = BTreeMap::new();
    for (k, (f_sum, i_sum, cnt)) in agg_by_arm {
        let mf = f_sum / cnt as f64;
        let mi = i_sum / cnt as f64;
        println!("  {:26}: init={:.5}, final_f16={:.5}", k, mi, mf);
        agg_summary.insert(k, serde_json::json!({ "mean_initial_rel_mse": mi, "mean_final_f16_rel_mse": mf, "matrices": cnt }));
    }

    fs::write(
        deliv.join("WEIGHT-DISTRIBUTION-ATLAS.json"),
        serde_json::to_string_pretty(&serde_json::json!({
            "gaussian_codebooks": {
                "b2": cb_gauss_2,
                "b3": cb_gauss_3,
                "b4": cb_gauss_4,
            },
            "empirical_jina_codebooks": {
                "b2": cb_emp_2,
                "b3": cb_emp_3,
                "b4": cb_emp_4,
            },
            "aggregate_by_arm": agg_summary,
            "sample_layers_0_6_11": matrix_records,
        }))?,
    )?;
    fs::write(
        deliv.join("LAYER-SENSITIVITY-ATLAS.json"),
        serde_json::to_string_pretty(&serde_json::json!({
            "layer_projection_sensitivity_b4": sensitivity_rows,
        }))?,
    )?;
    println!("Expeditions A & B complete.");
    Ok(())
}
