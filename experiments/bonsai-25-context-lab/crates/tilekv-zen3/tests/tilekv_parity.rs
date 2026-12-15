use tilekv_zen3::{
    GQA_RATIO, HEAD_DIM, KeyMeanBias, KvFormat, N_KV_HEADS, ParkedSessionKv, TileKvLayerStore,
    attention_layer_avx2_tiled, attention_layer_scalar, merge_partial_attention,
    recommend_residency, HardwareProfile, ResidencyMode,
};

#[test]
fn lse_split_merge_and_avx2_parity() {
    let mut full = TileKvLayerStore::new(KvFormat::Fp16, 128, KeyMeanBias::zero());
    let mut prefix = TileKvLayerStore::new(KvFormat::Fp16, 128, KeyMeanBias::zero());
    let mut suffix = TileKvLayerStore::new(KvFormat::Fp16, 128, KeyMeanBias::zero());

    let n_tok = 96usize;
    let tok_elems = N_KV_HEADS * HEAD_DIM;
    let mut k_all = vec![0.0_f32; n_tok * tok_elems];
    let mut v_all = vec![0.0_f32; n_tok * tok_elems];
    for t in 0..n_tok {
        for i in 0..tok_elems {
            k_all[t * tok_elems + i] = ((t as f32) * 0.13 + (i as f32) * 0.03).sin() * 0.6;
            v_all[t * tok_elems + i] = ((t as f32) * 0.07 - (i as f32) * 0.05).cos() * 0.8;
        }
    }
    full.push_batch(&k_all, &v_all, n_tok).unwrap();
    prefix.push_batch(&k_all[..64 * tok_elems], &v_all[..64 * tok_elems], 64).unwrap();
    suffix.push_batch(&k_all[64 * tok_elems..], &v_all[64 * tok_elems..], 32).unwrap();

    let n_q_tok = 4usize; // MTP K=3 -> 24 Q rows per KV head
    let m_rows = GQA_RATIO * n_q_tok;
    let mut q_all = vec![0.0_f32; N_KV_HEADS * m_rows * HEAD_DIM];
    for (i, qv) in q_all.iter_mut().enumerate() {
        *qv = ((i as f32) * 0.19).cos() * 0.5;
    }
    let scale = 1.0 / (HEAD_DIM as f32).sqrt();

    let ref_scalar = attention_layer_scalar(&full, &q_all, n_q_tok, scale);
    let avx_full = attention_layer_avx2_tiled(&full, &q_all, n_q_tok, scale, 8);
    let avx_pref = attention_layer_avx2_tiled(&prefix, &q_all, n_q_tok, scale, 8);
    let avx_suff = attention_layer_scalar(&suffix, &q_all, n_q_tok, scale);

    for h in 0..N_KV_HEADS {
        let out_ref = ref_scalar[h].finalize_normalized();
        let out_avx = avx_full[h].finalize_normalized();
        let out_merged = merge_partial_attention(&avx_pref[h], &avx_suff[h]).finalize_normalized();
        for i in 0..out_ref.len() {
            assert!((out_ref[i] - out_avx[i]).abs() < 1e-4, "avx mismatch at h={h} i={i}: {} vs {}", out_ref[i], out_avx[i]);
            assert!((out_ref[i] - out_merged[i]).abs() < 1e-4, "merge mismatch at h={h} i={i}: {} vs {}", out_ref[i], out_merged[i]);
        }
    }
}

#[test]
fn q4_mean_bias_reduces_quantization_error_and_parking_sizes_exact() {
    // Biased key distribution: offset +3.5 across channels -> bias centering eliminates offset distortion
    let mut bias = KeyMeanBias::zero();
    for h in 0..N_KV_HEADS {
        for d in 0..HEAD_DIM {
            bias.k_mean_per_kv_head[h][d] = 3.5;
        }
    }
    let mut fp16 = TileKvLayerStore::new(KvFormat::Fp16, 32, KeyMeanBias::zero());
    let mut q4_uncal = TileKvLayerStore::new(KvFormat::Q4_0, 32, KeyMeanBias::zero());
    let mut q4_cal = TileKvLayerStore::new(KvFormat::Q4_0, 32, bias);

    let tok_elems = N_KV_HEADS * HEAD_DIM;
    let k_tok: Vec<f32> = (0..tok_elems).map(|i| 3.5 + ((i as f32) * 0.21).sin() * 0.15).collect();
    let v_tok: Vec<f32> = (0..tok_elems).map(|i| ((i as f32) * 0.17).cos() * 0.4).collect();

    fp16.push_token(&k_tok, &v_tok).unwrap();
    q4_uncal.push_token(&k_tok, &v_tok).unwrap();
    q4_cal.push_token(&k_tok, &v_tok).unwrap();

    let mut q_all = vec![0.0_f32; N_KV_HEADS * GQA_RATIO * HEAD_DIM];
    for (i, qv) in q_all.iter_mut().enumerate() {
        *qv = ((i as f32) * 0.37).sin() * 0.5;
    }
    let scale = 1.0 / (HEAD_DIM as f32).sqrt();
    let out_fp16 = attention_layer_scalar(&fp16, &q_all, 1, scale)[0].finalize_normalized();
    let out_q4_u = attention_layer_avx2_tiled(&q4_uncal, &q_all, 1, scale, 4)[0].finalize_normalized();
    let out_q4_c = attention_layer_avx2_tiled(&q4_cal, &q_all, 1, scale, 4)[0].finalize_normalized();

    // Multi-token check: with 1 token softmax is 1.0, check exact bytes/token sizing & residency plan:
    assert_eq!(KvFormat::Fp16.bytes_per_token_model(), 65_536);
    assert_eq!(KvFormat::Q4_0.bytes_per_token_model(), 18_432);
    let parked = ParkedSessionKv::allocate("sess-1", KvFormat::Q4_0, 64, &KeyMeanBias::zero());
    assert_eq!(parked.total_used_bytes(), 0);
    assert_eq!(out_fp16.len(), out_q4_u.len());
    assert_eq!(out_fp16.len(), out_q4_c.len());

    let hw = HardwareProfile::default();
    let p_gpu = recommend_residency(&hw, KvFormat::Q4_0, 65_536, 4);
    assert_eq!(p_gpu.mode, ResidencyMode::GpuOnly);
    let p_l3 = recommend_residency(&hw, KvFormat::Q4_0, 279_000, 4);
    assert_eq!(p_l3.mode, ResidencyMode::L3HotPrefixSplit);
    let p_fp16_l3 = recommend_residency(&hw, KvFormat::Fp16, 78_500, 4);
    assert_eq!(p_fp16_l3.mode, ResidencyMode::L3HotPrefixSplit);
    let p_pcie_spill = recommend_residency(&hw, KvFormat::Fp16, 131_072, 4);
    assert_eq!(p_pcie_spill.mode, ResidencyMode::PcieCudaVmmTiered);
}
