use half::f16;
use memorphosis_cpu::{CpuKvFormat, CpuPrefixKvCache, HEAD_DIM, N_FULL_LAYERS, N_KV_HEADS, N_Q_HEADS};

#[test]
fn cpu_prefix_kv_fp16_and_rollback_match_scalar() {
    let mut cache = CpuPrefixKvCache::new(CpuKvFormat::Fp16, 1, N_KV_HEADS, HEAD_DIM);
    let mut ks = Vec::new();
    let mut vs = Vec::new();
    for t in 0..40usize {
        let k: Vec<u16> = (0..N_KV_HEADS * HEAD_DIM)
            .map(|i| f16::from_f32((((t * 13 + i) % 97) as f32 - 48.0) * 0.02).to_bits())
            .collect();
        let v: Vec<u16> = (0..N_KV_HEADS * HEAD_DIM)
            .map(|i| f16::from_f32((((t * 7 + i * 3) % 89) as f32 - 44.0) * 0.025).to_bits())
            .collect();
        cache.append_token_layer(0, &k, &v).unwrap();
        ks.push(k);
        vs.push(v);
    }
    cache.set_n_tokens(40);

    let q: Vec<f32> = (0..N_Q_HEADS * HEAD_DIM)
        .map(|i| ((i as f32) * 0.017).sin() * 0.5)
        .collect();
    let scale = 1.0f32 / (HEAD_DIM as f32).sqrt();
    let (out, lse) = cache.prefix_attention_partial(0, &q, scale).unwrap();

    // Exact scalar reference for head 0 and head 6 (kv_head 0 and 1)
    for qh in [0usize, 6usize, 23usize] {
        let kvh = qh / 6;
        let q_vec = &q[qh * HEAD_DIM..(qh + 1) * HEAD_DIM];
        let mut logits = Vec::with_capacity(40);
        let mut mmax = f32::NEG_INFINITY;
        for kv_tok in ks.iter().take(40) {
            let kv = &kv_tok[kvh * HEAD_DIM..(kvh + 1) * HEAD_DIM];
            let mut dot = 0.0f32;
            for d in 0..HEAD_DIM {
                dot += q_vec[d] * f16::from_bits(kv[d]).to_f32();
            }
            let s = dot * scale;
            mmax = mmax.max(s);
            logits.push(s);
        }
        let exps: Vec<f32> = logits.iter().map(|&s| (s - mmax).exp()).collect();
        let sum_exp: f32 = exps.iter().sum();
        let ref_lse = mmax + sum_exp.ln();
        assert!((lse[qh] - ref_lse).abs() < 1e-4, "lse mismatch qh={qh}: {} vs {}", lse[qh], ref_lse);
        for d in 0..HEAD_DIM {
            let mut ref_o = 0.0f32;
            for t in 0..40 {
                let vv = &vs[t][kvh * HEAD_DIM..(kvh + 1) * HEAD_DIM];
                ref_o += (exps[t] / sum_exp) * f16::from_bits(vv[d]).to_f32();
            }
            assert!((out[qh * HEAD_DIM + d] - ref_o).abs() < 1e-4, "out mismatch");
        }
    }

    // Speculative rollback check: append 8 more then truncate back to 40
    let mut cache2 = CpuPrefixKvCache::new(CpuKvFormat::Fp16, N_FULL_LAYERS, N_KV_HEADS, HEAD_DIM);
    for l in 0..N_FULL_LAYERS {
        for t in 0..48 {
            cache2.append_token_layer(l, &ks[t % 40], &vs[t % 40]).unwrap();
        }
    }
    cache2.set_n_tokens(48);
    cache2.truncate(40);
    assert_eq!(cache2.n_tokens, 40);
    let (out2, lse2) = cache2.prefix_attention_partial(0, &q, scale).unwrap();
    for i in 0..out.len() {
        assert!((out[i] - out2[i]).abs() < 1e-6);
    }
    for i in 0..lse.len() {
        assert!((lse[i] - lse2[i]).abs() < 1e-6);
    }
}
